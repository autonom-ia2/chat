# "Criar campanha" de um grupo da lista de Relacionamentos (#4144, #2970): as pessoas viram um Público de Campanhas, e a
# tela abre a campanha nova com ele escolhido. Quem grava é o CampaignJourney::AudienceWriter, o mesmo da Prospecção e da
# busca por conversa: nada é importado, e nenhum contato muda.
#
# Quem pediu para não receber, quem está bloqueado e quem não tem telefone nem e-mail ficam de fora
# (ConversationAudience::Reach), e a tela diz quantas pessoas foram. O envio confere tudo de novo. Sem ninguém que possa
# receber, recusa com `ninguem_recebe`.
#
# Tocar de novo (voltou, ou tocou duas vezes) devolve o mesmo Público, enquanto ele tem as mesmas pessoas, com os mesmos
# dados, e nenhuma campanha: "Públicos" não enche de cópias. Com o telefone ou o e-mail de alguém corrigido nasce outro,
# porque o envio só vai para o telefone e o e-mail que estão na linha.
class Relacionamentos::CriarPublico
  SOURCE = 'relacionamentos'.freeze
  NINGUEM_RECEBE = 'ninguem_recebe'.freeze
  FATIA = 1_000
  VALE_POR = 1.day
  # O que a linha guarda da pessoa e o envio ou a mensagem usam.
  DADOS_DA_LINHA = %i[contact_id normalized_phone_hash normalized_email_hash normalized_name company_name].freeze

  def initialize(account:, user:, pessoa_ids:, nome:)
    @account = account
    @user = user
    @pessoa_ids = ids_de(pessoa_ids)
    @nome = nome.to_s.strip.first(CampaignJourney::AudienceWriter::MAX_NAME)
  end

  # { publico_id:, entraram:, de_fora: }
  def call
    recusar('escolha pelo menos uma pessoa') if @pessoa_ids.empty?
    recusar('o público precisa de um nome') if @nome.blank?

    linhas = linhas_de_quem_recebe
    recusar(NINGUEM_RECEBE) if linhas.empty?

    publico = um_por_vez { ja_guardado(linhas) || gravar(linhas) }
    { publico_id: publico.id, entraram: linhas.size, de_fora: @pessoa_ids.size - linhas.size }
  end

  private

  def ids_de(valores)
    Array(valores).map { |valor| Integer(valor.to_s, 10, exception: false) || recusar('pessoa_ids em formato inválido') }.uniq
  end

  # Na ordem em que chegaram. A pessoa de outra conta, ou que já foi apagada, só não entra.
  def linhas_de_quem_recebe
    @pessoa_ids.each_slice(FATIA).flat_map do |ids|
      recebem = pessoas_com_empresa.where(id: ids).reject { |pessoa| ConversationAudience::Reach.reason_for(pessoa) }.index_by(&:id)
      recebem.values_at(*ids).compact.map { |pessoa| Autonomia::Prospecting::AudienceRows.row_for(pessoa) }
    end
  end

  # A empresa cadastrada é do Enterprise.
  def pessoas_com_empresa
    Contact.reflect_on_association(:company) ? @account.contacts.includes(:company) : @account.contacts
  end

  # Dois toques da mesma pessoa ao mesmo tempo: o segundo espera e acha o Público do primeiro.
  def um_por_vez
    ActiveRecord::Base.transaction do
      User.lock.find(@user.id)
      yield
    end
  end

  def gravar(linhas)
    CampaignJourney::AudienceWriter.new(@account, user: @user, source: SOURCE).perform(@nome, linhas)
  rescue CampaignJourney::AudienceWriter::Error => e
    # A pessoa apagada entre a leitura e a gravação (foreign_contact): recusa, não erro do servidor.
    recusar(e.message)
  end

  def ja_guardado(linhas)
    publico = @account.campaign_imports.completed.where(user_id: @user.id, name: @nome, created_at: VALE_POR.ago..)
                      .where("campaign_imports.options->>'source' = ?", SOURCE).where.missing(:campaign_audience_links).order(id: :desc).first
    publico if publico && publico.campaign_import_rows.status_imported.pluck(*DADOS_DA_LINHA).to_set == dados_de(linhas)
  end

  def dados_de(linhas)
    linhas.to_set { |linha| CampaignJourney::AudienceWriter.row_attributes(linha).values_at(*DADOS_DA_LINHA) }
  end

  def recusar(mensagem)
    raise Relacionamentos::PedidoInvalido, mensagem
  end
end
