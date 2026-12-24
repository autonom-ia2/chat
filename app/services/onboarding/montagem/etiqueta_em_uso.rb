# Alguém já usa a etiqueta que o Guia criou (#4087)? Então a correção não a tira: o contato, a automação ou a campanha
# ficariam sem ela. Usa pela etiqueta em si (conversa e contato), pelo título ou pelo id, conforme a tela que a guardou.
class Onboarding::Montagem::EtiquetaEmUso
  PELO_TITULO = {
    'AutomationRule' => %w[conditions actions], 'Macro' => %w[actions], 'CustomFilter' => %w[query], 'Inbox' => %w[csat_config],
    'Autonomia::Agents::Agent' => %w[config]
  }.freeze
  # A receita da automação guarda título no gatilho e id na campanha.
  PELO_TITULO_OU_ID = {
    'Campaign' => %w[audience], 'WhatsappApiCampaign' => %w[audience], 'CampaignJourneyDraft' => %w[payload],
    'Autonomia::Automacao::Versao' => %w[receita], 'Crm::SavedView' => %w[config]
  }.freeze
  LIGADAS = %w[CampaignImportLabel EmailList Etiquetas::Nome].freeze

  def initialize(etiqueta)
    @etiqueta = etiqueta
    @account = etiqueta.account
  end

  def em_uso?
    marcada? || LIGADAS.any? { |modelo| modelo.constantize.exists?(label_id: @etiqueta.id) } ||
      @account.auto_resolve_label.to_s.casecmp?(@etiqueta.title) ||
      guardada?(PELO_TITULO, [@etiqueta.title]) ||
      guardada?(PELO_TITULO_OU_ID, [@etiqueta.title, @etiqueta.id, @etiqueta.id.to_s])
  end

  private

  def marcada?
    @etiqueta.conversations.exists? || @account.contacts.tagged_with(@etiqueta.title, on: :labels).exists?
  end

  # Em qualquer nível do que a tela guardou, e só o valor inteiro: "pneu" não é "pneu-novo".
  def guardada?(onde, valores)
    onde.any? do |modelo, colunas|
      colunas.any? do |coluna|
        modelo.constantize.where(account_id: @account.id).exists?(
          ["jsonb_path_exists(#{coluna}, '$.** ? (@ == $valores[*])', CAST(:valores AS jsonb))", { valores: { valores: valores }.to_json }]
        )
      end
    end
  end
end
