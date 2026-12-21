# O perfil de quem escreve no Direct (#4009): os 7 campos que a Meta entrega (nome, @, foto, seguidores, se a pessoa segue
# o perfil da caixa, se ele a segue e se é verificada), gravados no contato.
#
# - Quem chega sem contato na caixa é lido na hora (Instagram::MessageText), porque o contato nasce dessa leitura. Quem já
#   tem contato (o privado de um comentário o cria sem perfil) é lido aqui, num job: a mensagem não espera a Meta nem segura
#   a trava do InstagramEventsJob.
# - Relê quando a última leitura passou de VALE_POR ou foi de outra caixa: "segue" é sempre em relação ao perfil daquela
#   caixa, e contatos mesclados podem ter mais de uma. A leitura que não deu espera ESPERA antes de tentar de novo.
# - A Meta só libera o perfil de quem já escreveu: antes disso, erro 230, que não é falha.
# - O nome e a foto só mudam enquanto são os automáticos (nenhum dos dois que a equipe pôs é trocado).
# - Só caixas do Channel::Instagram. O Instagram que chega pela Página do Messenger (Channel::FacebookPage) segue como antes.
class Instagram::PerfilDaPessoa
  CAMPOS = %w[name username profile_pic follower_count is_user_follow_business is_business_follow_user is_verified_user].freeze
  # Em additional_attributes, o campo da Meta de cada chave.
  FICHA = %w[follower_count is_user_follow_business is_business_follow_user is_verified_user].index_by { |campo| "social_instagram_#{campo}" }.freeze
  # Em additional_attributes: { 'inbox_id', 'at' (epoch) } da última leitura que a Meta respondeu.
  LEITURA = 'instagram_profile_read'.freeze
  VALE_POR = 24.hours
  ESPERA = 1.hour
  SEM_CONSENTIMENTO = 230

  # Chamado quando a pessoa escreve. Várias mensagens seguidas pedem uma leitura só.
  def self.reler_se_preciso(contact_inbox)
    return unless contact_inbox&.contact && contact_inbox.inbox.channel.is_a?(Channel::Instagram)
    return if em_dia?(contact_inbox)
    return unless Redis::Alfred.set("instagram:perfil:#{contact_inbox.id}", 1, nx: true, ex: ESPERA.to_i)

    Instagram::PerfilDaPessoaJob.perform_later(contact_inbox.id)
  end

  def self.em_dia?(contact_inbox)
    leitura = contact_inbox.contact.additional_attributes.to_h[LEITURA].to_h
    leitura['inbox_id'] == contact_inbox.inbox_id && leitura['at'].to_i > VALE_POR.ago.to_i
  end

  # O que a leitura grava em additional_attributes, por cima do que o contato já tem. O campo que a Meta não disse sai: o
  # valor antigo podia ser do perfil de outra caixa. O @ que a equipe digitou nas redes do contato fica.
  def self.atributos(perfil, atuais, inbox)
    atuais = atuais.to_h
    redes = atuais['social_profiles'].to_h
    # TODO: Remove this once we show the social_instagram_user_name in the UI instead of the username
    redes = redes.merge('instagram' => perfil['username']) if [nil, '', atuais['social_instagram_user_name']].include?(redes['instagram'])
    atuais.except(*FICHA.keys).merge(FICHA.transform_values { |campo| perfil[campo] }.compact).merge(
      'social_profiles' => redes,
      'social_instagram_user_name' => perfil['username'],
      LEITURA => { 'inbox_id' => inbox.id, 'at' => Time.current.to_i }
    )
  end

  def initialize(contact_inbox)
    @contact_inbox = contact_inbox
    @inbox = contact_inbox.inbox
    @contact = contact_inbox.contact
  end

  # Falha passageira sobe (Instagram::CommentsClient::Unavailable) para o job tentar de novo. O resto não muda o contato.
  def reler!
    return if @inbox.channel.reauthorization_required?

    resultado = Instagram::CommentsClient.new(@inbox.channel).profile(@contact_inbox.source_id)
    return gravar!(resultado.data) if resultado.ok
    return if resultado.error_code == SEM_CONSENTIMENTO
    return @inbox.channel.authorization_error! if resultado.token_invalid?

    raise Instagram::CommentsClient::Unavailable, 'profile' if resultado.transient?
  end

  private

  # Com trava e sem as validações, como ContactCustomer: dado antigo fora do formato não impede a leitura.
  def gravar!(perfil)
    return if perfil['username'].blank?

    @contact.with_lock { gravar_no_contato(perfil, @contact.additional_attributes.to_h) }
    foto = perfil['profile_pic']
    Avatar::AvatarFromUrlJob.perform_later(@contact, foto) if foto.present? && !@contact.avatar.attached?
  end

  def gravar_no_contato(perfil, antes)
    depois = self.class.atributos(perfil, antes, @inbox)
    @contact.name = perfil['name'].truncate(ApplicationRecord::MAX_STRING_COLUMN_LENGTH, omission: '') if trocar_nome?(perfil, antes)
    if @contact.changed? || antes.except(LEITURA) != depois.except(LEITURA)
      @contact.additional_attributes = depois
      @contact.save!(validate: false)
    else
      # Só a hora da leitura mudou: sem callbacks, para não avisar painel, webhooks e automações.
      @contact.update_columns(additional_attributes: depois) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  # Os nomes que o sistema põe: o @ de agora ou o de antes (quem veio de comentário) e o "Unknown" de Instagram::MessageText.
  def trocar_nome?(perfil, antes)
    return false if perfil['name'].blank?

    automaticos = [perfil['username'], antes['social_instagram_user_name'], antes.dig('social_profiles', 'instagram'),
                   "Unknown (IG: #{@contact_inbox.source_id})"]
    @contact.name.blank? || automaticos.include?(@contact.name)
  end
end
