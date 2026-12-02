# Cuidar dos comentários (#3306), "só para quem segue": a pessoa tocou num botão do caminho (Caminho) ou, quando a Meta não
# aceitou o botão, respondeu. Confere se ela segue o perfil e manda o que vem a seguir.
#
# - O toque do botão vem pelo webhook (`receber!`) com o id do caminho assinado: só vale o nosso, da caixa que o mandou e de
#   quem o recebeu. Ele entra na conversa como atividade, e não como mensagem recebida: o agente da caixa, o robô e as
#   automações não respondem por cima dele, e a conversa resolvida não abre.
# - O toque é um pedido da pessoa: é atendido mesmo com alguém da equipe na conversa.
# - A resposta sem botão (`resposta!`) é uma mensagem comum, que o agente ou a equipe também veem. Nada lê o que ela diz:
#   qualquer uma vale como toque, menos depois de a equipe escrever na conversa. Quem já ouviu que não apareceu entre os
#   seguidores não ouve de novo a cada mensagem: a IA só volta a falar quando ela seguir.
# - O mesmo toque não é atendido duas vezes (o webhook repetido traz o mesmo id), e dois toques ao mesmo tempo viram um só:
#   o segundo só fica anotado. Quem já recebeu não recebe de novo.
# - Quem segue: a Meta diz `true` ou `false`. Se ela responde sem dizer, a pessoa recebe. Se ela está fora do ar, a pessoa lê
#   que não deu para conferir, com o botão outra vez: a IA nunca diz que ela não segue sem saber.
# - A mensagem não saiu: a conversa abre e vai à equipe, uma vez, dizendo o porquê. Um novo toque tenta de novo o que faltou.
class Crm::MetaAds::ComentariosIa::Toque
  CONVERSA = Crm::MetaAds::ComentariosIa::Conversa
  EQUIPE = Autonomia::Agents::Operate::PessoaDaEquipe

  # Do webhook. true: o toque é de um caminho, e não vira mensagem. Com o cuidado pausado, sem o privado ou sem a flag, e com
  # outra pessoa no lugar de quem recebeu, false: ele segue como qualquer mensagem recebida, para nada sumir em silêncio.
  def self.receber!(messaging, channel)
    caminho, botao = Crm::MetaAdsCommentPath.do_payload(messaging.dig(:postback, :payload))
    return false if caminho.nil?
    # O mesmo Instagram pode estar em mais de uma conta: o botão é só da que o mandou.
    return true unless caminho.inbox_id == channel.inbox&.id
    return false unless ligado?(caminho) && de_quem_recebeu?(caminho, messaging.dig(:sender, :id).to_s)

    Crm::MetaAds::ComentariosIa::ToqueJob.perform_later(caminho.id, botao, messaging.dig(:postback, :mid))
    true
  end

  # Do message.created: a mensagem recebida de quem não ganhou o botão.
  def self.resposta!(message)
    caminho = Crm::MetaAdsCommentPath.esperando_resposta.where(inbox_id: message.inbox_id, person_id: message.conversation.contact_inbox&.source_id)
                                     .order(:id).last
    return if caminho.nil? || !ligado?(caminho) || equipe_escreveu?(caminho, message.conversation)

    Crm::MetaAds::ComentariosIa::ToqueJob.perform_later(caminho.id)
  end

  def self.ligado?(caminho)
    caminho.care.status == 'on' && caminho.care.no_privado? && caminho.account.feature_enabled?(Crm::MetaAds::ComentariosIa::Cuidar::FLAG)
  end

  # Sem a confirmação do envio, o caminho ainda não sabe de quem é: o primeiro toque diz.
  def self.de_quem_recebeu?(caminho, pessoa)
    return false if pessoa.blank?

    caminho.update!(person_id: pessoa) if caminho.person_id.nil?
    caminho.person_id == pessoa
  end

  # Pela plataforma ou pelo celular. Os envios do caminho também voltam como eco, com a marca de envio automático.
  def self.equipe_escreveu?(caminho, conversation)
    conversation.messages.outgoing.where(created_at: caminho.asked_at..).any? do |message|
      EQUIPE.da_pessoa?(message) || (EQUIPE.eco_do_celular?(message) && !EQUIPE.envio_automatico?(message))
    end
  end

  # botao: o do caminho; nil na resposta sem botão. mid: o id do toque na Meta.
  def initialize(path, botao: nil, mid: nil)
    @path = path
    @botao = botao
    @mid = mid
    @caminho = Crm::MetaAds::ComentariosIa::Caminho.new(path)
  end

  def call
    return unless pegar!

    begin
      atender
    rescue Crm::MetaAds::ComentariosIa::Caminho::NaoSaiu
      nao_saiu
    rescue StandardError => e
      ChatwootExceptionTracker.new(e, account: @path.account).capture_exception
      nao_saiu
    ensure
      @path.update!(working_at: nil)
    end
  end

  private

  def pegar!
    @path.with_lock do
      next false if repetido?

      CONVERSA.atividade!(@caminho.conversa, traduzir('tapped', button: @path.care.path_texts[@botao]), source_id: @mid) if @botao
      next false if @path.trabalhando? || @path.received_at

      agora = Time.current
      @path.update!(working_at: agora, tapped_at: @path.tapped_at || agora, asked_at: @path.asked_at || agora)
    end
  end

  def repetido?
    @mid.present? && @path.inbox.messages.exists?(source_id: @mid)
  end

  # O dono trocou o jeito de entregar depois do botão: vale o de agora, sem conferir nada.
  def atender
    return @caminho.entregar! unless @path.care.so_seguidor?

    case segue
    when :sim then seguiu
    when :nao then pedir_para_seguir
    else @caminho.perguntar!(:unknown) unless ja_lembrou?
    end
  end

  def seguiu
    @path.update!(followed_at: Time.current) if @path.not_following_at && @path.followed_at.nil?
    @caminho.entregar!
  end

  def pedir_para_seguir
    return if ja_lembrou?

    if @path.not_following_at
      @caminho.perguntar!('not_yet')
      @path.update!(reminded_at: Time.current)
    else
      @caminho.perguntar!('ask')
      @path.update!(not_following_at: Time.current)
    end
  end

  # Só na resposta sem botão: ali a pessoa pode estar falando de outra coisa.
  def ja_lembrou?
    @botao.nil? && @path.reminded_at.present?
  end

  def segue
    resultado = Instagram::CommentsClient.new(@path.inbox.channel).follows_business(@path.person_id)
    return :fora_do_ar if !resultado.ok && resultado.transient?

    resultado.data.to_h['is_user_follow_business'] == false ? :nao : :sim
  end

  def nao_saiu
    conversation = @caminho.conversa
    CONVERSA.atividade!(conversation, traduzir('path_failed'))
    return if @path.failed_at

    @path.update!(failed_at: Time.current)
    conversation.update!(status: :open)
    CONVERSA.entregar(conversation) if conversation.assignee_id.nil?
  end

  def traduzir(chave, **)
    CONVERSA.traduzir(@path, chave, **)
  end
end
