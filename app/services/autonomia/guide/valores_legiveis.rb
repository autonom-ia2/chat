# O que vai ser gravado, em linguagem de gente, para o cartão de confirmação do
# Guia: "Automação: Novo lead · Descrição: Leads do formulário". Sem isso a
# confirmação seria só a frase do modelo, que pode suavizar ou errar um valor —
# e a pessoa confirmaria sem ver o que de fato vai ser gravado.
#
# O identificador da rota entra junto, e isso importa mais do que parece: num
# DELETE o corpo é sempre vazio, então a tela mostrava a frase e o aviso de que
# não tem volta — e NADA sobre qual registro ia sumir. Se o modelo errasse o
# id, a pessoa não tinha como perceber antes de clicar.
#
# Valor composto (as condições de uma automação, uma lista de passos) não vira
# texto aqui: impresso cru, saía `{"values" => [3], ...}` na tela (conta 16,
# 05/10/2026). Ele é contado em `ajustes`, e a tela mostra a prévia da
# automação ou "e mais N ajustes".
class Autonomia::Guide::ValoresLegiveis
  # Rotas em que o formato não traz o modelo do `:id`, ou traz o de outra tabela (apagar um funil mexe em cards).
  MODELO_DA_ROTA = {
    'autonomia/agents' => 'Autonomia::Agents::Agent', 'contacts' => 'Contact', 'crm/cards' => 'Crm::Card',
    'crm/meetings' => 'Crm::Meeting', 'crm/pipelines' => 'Crm::Pipeline', 'crm/stages' => 'Crm::PipelineStage',
    'email_campaigns/ai/campaigns' => 'EmailCampaign', 'email_campaigns/campaigns' => 'EmailCampaign'
  }.freeze

  def initialize(account:, acao:, dados:, conferencia:, account_user: nil)
    @account = account
    @acao = acao.to_s
    @dados = dados
    @conferencia = conferencia
    @account_user = account_user
  end

  def para_tela
    { detalhe: texto, ajustes: ajustes, **(campanha&.decisao).to_h }
  end

  # Campanha: um item por linha (`CartaoDaCampanha`), depois o que ela não conta, e a mensagem no fim.
  def texto
    return [*campanha.linhas, *campos_legiveis, campanha.mensagem].compact.join("\n").presence if campanha

    textos = alvo.filter_map { |campo, valor| registro_legivel(campo, valor) } + campos_legiveis
    textos.join(' · ').presence
  end

  def ajustes
    por_contar.values.count { |valor| composto?(valor) }
  end

  private

  def campanha
    return @campanha if defined?(@campanha)

    @campanha = ::Autonomia::Guide::CartaoDaCampanha.para(
      account: @account, account_user: @account_user, acao: @acao, caminho: alvo, valores: @conferencia.valores
    )
  end

  def alvo = (@dados[:caminho] || {}).to_h.transform_keys(&:to_s).slice(*parametros_da_rota)
  def por_contar = campanha ? @conferencia.valores.except(*campanha.contados) : @conferencia.valores
  def campos_legiveis = por_contar.filter_map { |campo, valor| campo_legivel(campo, valor) }

  # Só o que a rota da ação declara (`:id` em `automation_rules/:id`). O resto do
  # caminho veio do modelo e nem é usado na chamada — não vira nome de registro.
  def parametros_da_rota
    @acao.split.last.to_s.split('/').filter_map { |parte| parte.delete_prefix(':') if parte.start_with?(':') }
  end

  def campo_legivel(campo, valor)
    return if composto?(valor)

    texto = Array.wrap(valor).map { |item| valor_legivel(item) }.join(', ')
    "#{rotulo(campo)}: #{texto}" if texto.present?
  end

  # Sim ou não, no idioma de quem está olhando (#4167).
  def valor_legivel(valor)
    return valor.to_s unless [true, false].include?(valor)

    I18n.t(valor ? 'yes' : 'no', scope: 'autonomia.guide.values')
  end

  def composto?(valor)
    valor.is_a?(Hash) || (valor.is_a?(Array) && valor.any? { |item| item.is_a?(Hash) || item.is_a?(Array) })
  end

  # O registro da rota pelo que ele é e pelo nome ("Etiqueta: vip") — "Registro: 8" não diz a
  # quem confirma o que vai mudar. Só registro desta conta: de outra, fica o número.
  def registro_legivel(campo, valor)
    modelo = modelo_do_registro(campo)
    return "#{rotulo(campo)}: #{valor}" if modelo.nil?

    tipo = I18n.t("autonomia.guide.records.#{modelo.model_name.i18n_key}", default: rotulo(campo))
    "#{tipo}: #{nome_do_registro(modelo, valor) || valor}"
  end

  # `id` é o registro da própria ação (o modelo vem da rota ou do formato dela); `inbox_id`
  # e afins, o registro que o nome do campo diz.
  # Na campanha o `id` da rota não é o do banco (ou é o de outra tabela): sem o cartão dela, fica o número.
  def modelo_do_registro(campo)
    return if ::Autonomia::Guide::CartaoDaCampanha::LEITORES.key?(@acao)

    modelo = (campo == 'id' ? modelo_da_acao : campo.delete_suffix('_id').classify).to_s.safe_constantize
    modelo if da_conta?(modelo) && (campo != 'id' || modelo.table_name.end_with?(colecao.split('/').last))
  end

  def da_conta?(modelo) = modelo.is_a?(Class) && modelo < ApplicationRecord && modelo.column_names.include?('account_id')

  # `crm/pipelines` em `DELETE crm/pipelines/:id`. O modelo do formato só vale quando é o desta coleção: de outra
  # tabela, o mesmo número daria o nome de um registro que não tem nada a ver.
  def colecao = @acao.split.last.to_s.split('/:id').first.to_s
  def modelo_da_acao = MODELO_DA_ROTA[colecao] || ::Autonomia::Guide::Formatos.para(@acao)&.dig('modelo')

  # `nome` é o da automação do motor novo (#2889).
  def nome_do_registro(modelo, id)
    registro = modelo.find_by(id: id, account_id: @account.id)
    %i[name title nome].filter_map { |atributo| registro.try(atributo).presence }.first if registro
  end

  # Nome de campo da API vira etiqueta legível, no idioma de quem está olhando.
  # Campo sem tradução aparece com o próprio nome, sem underline: melhor mostrar
  # um nome feio do que esconder o valor que vai ser gravado.
  def rotulo(campo)
    chave = "autonomia.guide.fields.#{campo}"
    return I18n.t(chave) if I18n.exists?(chave)

    campo.to_s.tr('_', ' ').capitalize
  end
end
