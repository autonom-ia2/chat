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
# automação ou "e mais N ajustes". O campo sem nome na língua da pessoa também:
# "Show on sidebar: Sim" não diz nada a ela (#4085).
#
# O que a frase do cartão já diz não se repete embaixo. O nome vem do banco: se
# o modelo apontou o registro errado, ele não está na frase, e aparece.
class Autonomia::Guide::ValoresLegiveis
  # Rotas em que o formato não traz o modelo do `:id`, ou traz o de outra tabela (apagar um funil mexe em cards).
  MODELO_DA_ROTA = {
    'autonomia/agents' => 'Autonomia::Agents::Agent', 'contacts' => 'Contact', 'crm/cards' => 'Crm::Card',
    'crm/meetings' => 'Crm::Meeting', 'crm/pipelines' => 'Crm::Pipeline', 'crm/stages' => 'Crm::PipelineStage',
    'email_campaigns/ai/campaigns' => 'EmailCampaign', 'email_campaigns/campaigns' => 'EmailCampaign'
  }.freeze
  # O registro que um campo do funil aponta.
  MODELO_DO_CAMPO = { 'card_id' => 'Crm::Card', 'pipeline_id' => 'Crm::Pipeline', 'stage_id' => 'Crm::PipelineStage' }.freeze
  # Código de cor: não há o que ler.
  SEM_O_QUE_LER = %w[color icon_color].freeze
  HORAS = %w[scheduled_at due_at starts_at ends_at].freeze
  AJUSTE = :ajuste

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

  def ajustes = lidos.count(AJUSTE)

  private

  def campanha
    return @campanha if defined?(@campanha)

    @campanha = ::Autonomia::Guide::CartaoDaCampanha.para(
      account: @account, account_user: @account_user, acao: @acao, caminho: alvo, valores: @conferencia.valores
    )
  end

  def alvo = (@dados[:caminho] || {}).to_h.transform_keys(&:to_s).slice(*parametros_da_rota)
  def por_contar = campanha ? @conferencia.valores.except(*campanha.contados) : @conferencia.valores
  def campos_legiveis = lidos.compact - [AJUSTE]

  # Cada campo a gravar: a linha dele, AJUSTE (só entra na conta) ou nil (nada a ler, ou a frase já diz).
  def lidos = @lidos ||= por_contar.map { |campo, valor| lido(campo.to_s, valor) }

  # Só o que a rota da ação declara (`:id` em `automation_rules/:id`). O resto do
  # caminho veio do modelo e nem é usado na chamada — não vira nome de registro.
  def parametros_da_rota
    @acao.split.last.to_s.split('/').filter_map { |parte| parte.delete_prefix(':') if parte.start_with?(':') }
  end

  def lido(campo, valor)
    return AJUSTE if composto?(valor)
    return if nada_a_ler?(campo, valor)
    return registro_legivel(campo, valor) if registro_com_nome?(campo, valor)

    rotulo?(campo) ? escrito(campo, valor) : AJUSTE
  end

  # A mensagem que não é nota interna já é o que a frase diz.
  def nada_a_ler?(campo, valor)
    return true if SEM_O_QUE_LER.include?(campo) || (campo == 'private' && valor.to_s == 'false')

    Array.wrap(valor).all? { |item| item.to_s.blank? }
  end

  def escrito(campo, valor)
    texto = Array.wrap(valor).map { |item| valor_legivel(campo, item) }.join(', ')
    "#{rotulo(campo)}: #{texto}" unless so_texto?(valor) && na_frase?(texto)
  end

  # "Não" e "30" podem estar na frase por outro motivo: sim, não e número aparecem sempre.
  def so_texto?(valor) = Array.wrap(valor).all?(String)

  def registro_com_nome?(campo, valor)
    modelo = modelo_do_registro(campo) if campo.end_with?('_id')
    modelo.present? && nome_do_registro(modelo, valor).present?
  end

  # Sim ou não, no idioma de quem está olhando (#4167), e a hora no fuso da conta.
  def valor_legivel(campo, valor)
    return hora_legivel(valor.to_s) if HORAS.include?(campo)
    return valor.to_s unless [true, false].include?(valor)

    I18n.t(valor ? 'yes' : 'no', scope: 'autonomia.guide.values')
  end

  def hora_legivel(texto)
    fuso = ActiveSupport::TimeZone[::Autonomia::Guide::Cabecalho.nome_do_fuso(@account).to_s] || Time.zone
    Time.zone.parse(texto)&.in_time_zone(fuso)&.strftime('%d/%m/%Y %H:%M') || texto
  rescue ArgumentError
    texto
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
    nome = nome_do_registro(modelo, valor)
    "#{tipo}: #{nome || valor}" unless na_frase?(nome)
  end

  # A frase do cartão já traz este texto, inteiro: "vip" não está em "vip-ouro".
  def na_frase?(texto)
    return false if texto.blank?

    antes, achado, depois = @dados[:descricao].to_s.downcase.partition(texto.to_s.strip.downcase)
    achado.present? && !de_palavra?(antes.last) && !de_palavra?(depois.first)
  end

  def de_palavra?(letra) = letra.present? && (letra.upcase != letra.downcase || ('0'..'9').cover?(letra) || %w[- _].include?(letra))

  # `id` é o registro da própria ação (o modelo vem da rota ou do formato dela); `inbox_id`
  # e afins, o registro que o nome do campo diz.
  # Na campanha o `id` da rota não é o do banco (ou é o de outra tabela): sem o cartão dela, fica o número.
  def modelo_do_registro(campo)
    return if ::Autonomia::Guide::CartaoDaCampanha::LEITORES.key?(@acao)

    modelo = (campo == 'id' ? modelo_da_acao : MODELO_DO_CAMPO[campo] || campo.delete_suffix('_id').classify).to_s.safe_constantize
    modelo if da_conta?(modelo) && (campo != 'id' || modelo.table_name.end_with?(colecao.split('/').last))
  end

  def da_conta?(modelo) = modelo.is_a?(Class) && modelo < ApplicationRecord && modelo.column_names.include?('account_id')

  # `crm/pipelines` em `DELETE crm/pipelines/:id`. O modelo do formato só vale quando é o desta coleção: de outra
  # tabela, o mesmo número daria o nome de um registro que não tem nada a ver.
  def colecao = @acao.split.last.to_s.split('/:id').first.to_s
  def modelo_da_acao = MODELO_DA_ROTA[colecao] || ::Autonomia::Guide::Formatos.para(@acao)&.dig('modelo')

  def nome_do_registro(modelo, id) = ::Autonomia::Guide::NomeDoRegistro.new(@account, @account_user).de(modelo, id)

  # Nome de campo da API vira etiqueta legível, no idioma de quem está olhando.
  def rotulo(campo) = I18n.t("autonomia.guide.fields.#{rotulo?(campo) ? campo : 'id'}")

  def rotulo?(campo) = I18n.exists?("autonomia.guide.fields.#{campo}")
end
