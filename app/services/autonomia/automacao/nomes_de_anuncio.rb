# Os nomes de anúncio que a conta já recebeu (#3474), para o editor oferecer a escolha do filtro "O último anúncio que o
# cliente clicou" (`card.anuncio`) e para o salvar avisar quando o valor escrito não é nenhum deles. São os nomes dos
# toques de anúncio das conversas da conta (`ad_name`, gravado por Crm::MetaAds::TouchEnricher) e os dos formulários de anúncio dos cards
# (`meta_lead_form.ad_name`). Toque que não é anúncio fica de fora, como em Valores::Anuncio.
#
# Quem não pode ver o anúncio de origem (Crm::AnuncioDeOrigem) não recebe nome nenhum.
#
# A varredura roda na requisição do editor, então tem teto: só as conversas com atividade e os cards criados nos
# últimos `JANELA` dias (o anúncio que ninguém clica há mais tempo sai da lista; um toque novo numa conversa antiga a
# traz de volta). O resultado fica `VALIDADE` guardado, com `race_condition_ttl` para a primeira abertura refazer a
# conta sozinha e as simultâneas lerem a anterior, sem repetir a consulta.
#
#   Autonomia::Automacao::NomesDeAnuncio.para(conta, user, account_user) -> nomes em ordem, para quem lê
#   Autonomia::Automacao::NomesDeAnuncio.da_conta(conta)                  -> nomes em ordem, sem conferir quem lê
module Autonomia::Automacao::NomesDeAnuncio
  JANELA = 180.days
  VALIDADE = 15.minutes
  NOME_DO_FORMULARIO = "metadata -> 'meta_lead_form' ->> 'ad_name'".freeze

  TOQUES_SQL = <<~SQL.squish.freeze
    SELECT DISTINCT toque ->> 'ad_name' AS nome, #{::Crm::AnuncioDeOrigem::Ids.sinais_sql('toque')}::text AS sinais
    FROM conversations
    CROSS JOIN LATERAL jsonb_array_elements(
      (CASE WHEN jsonb_typeof(conversations.additional_attributes -> 'campaign_touches') = 'array'
            THEN conversations.additional_attributes -> 'campaign_touches' ELSE '[]'::jsonb END) ||
      (CASE WHEN jsonb_typeof(conversations.additional_attributes -> 'campaign') = 'object'
            THEN jsonb_build_array(conversations.additional_attributes -> 'campaign') ELSE '[]'::jsonb END)
    ) AS toque
    WHERE conversations.account_id = :account_id
      AND conversations.last_activity_at >= :desde
      AND COALESCE(toque ->> 'ad_name', '') <> ''
  SQL
  private_constant :TOQUES_SQL

  module_function

  def para(conta, user, account_user)
    ::Crm::AnuncioDeOrigem.ve_no_contexto?(user, account_user) ? da_conta(conta) : []
  end

  # A varredura dos toques lê o JSON das conversas da conta: guardada por alguns minutos, o editor abre sem refazê-la.
  def da_conta(conta)
    Rails.cache.fetch(['nomes_de_anuncio', conta.id], expires_in: VALIDADE, race_condition_ttl: 30.seconds) do
      (dos_toques(conta) + dos_formularios(conta)).uniq.sort_by { |nome| [nome.downcase, nome] }
    end
  end

  # Cada nome vem com os sinais do toque que o trouxe (Crm::AnuncioDeOrigem::Ids.sinais_sql): só conta o que é anúncio.
  def dos_toques(conta)
    sql = ActiveRecord::Base.sanitize_sql_array([TOQUES_SQL, { account_id: conta.id, desde: JANELA.ago }])
    ActiveRecord::Base.connection.select_rows(sql).filter_map do |nome, sinais|
      nome if ::Crm::AnuncioDeOrigem::Ids.anuncio?([JSON.parse(sinais)])
    end
  end

  def dos_formularios(conta)
    conta.crm_cards.where(created_at: JANELA.ago..).where("COALESCE(#{NOME_DO_FORMULARIO}, '') <> ''").distinct.pluck(Arel.sql(NOME_DO_FORMULARIO))
  end
end
