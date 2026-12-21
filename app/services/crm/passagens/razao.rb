# O porquê de uma passagem (#3299, decisão do Rodrigo em 01/12: "só passa com motivo"). Interno: vai para o registro de
# passagens e para a linha do tempo do card, nunca para o cliente. Os quatro jeitos:
#
# 1. Pedido na conversa (a IA da Atribuição): o gatilho de passagem do funil, ou o da etapa, atendido. A frase é a
#    explicação da IA; `detalhes.gatilho`, o texto do gatilho que valia. Vem de quem chama (Crm::Entrega, pelo pedido).
# 2. O sistema moveu (troca de robô, triagem, outro canal, reabertura, assunto, pausa, mídia, escalada, rodízio, o robô
#    que passou): uma frase fixa por motivo (FIXAS, `crm.passagens.razoes`), no idioma da conta.
# 3. Uma pessoa fez à mão ('atribuicao' com a pessoa logada, 'ficou_ao_enviar', 'passar_para'): sem frase. Quem fez sabe.
# 4. Uma automação fez: o motivo 'automacao', o nome dela e o gatilho (da_automacao). Quem pediu fica vazio: a automação
#    nova age com o login de quem a ligou, e a passagem não pode sair no nome dessa pessoa.
#
# Sem pedido com frase, a IA da Atribuição não chega aqui: ela só pede a passagem com o gatilho atendido. A frase fixa de
# 'ia_crm' e de 'robo_pediu' cobre a espera gravada antes do #3299 (a marca não guardava a frase).
module Crm::Passagens::Razao
  AUTOMACAO = 'automacao'.freeze
  ESCALADA = 'escalada'.freeze
  RAZAO_MAXIMA = 500
  GATILHO_MAXIMO = 500
  # Motivo => chave da frase fixa. Fora daqui (os da pessoa), sem frase.
  FIXAS = %w[
    robo_desligado robo_pediu n8n ia_crm triagem outro_canal reabertura assunto contratado_pausado comentario pessoa_proxima
    recuperacao_falhou recuperacao_tarde rodizio escalada convite
  ].freeze

  module_function

  # As colunas da passagem: a frase de quem chama ou a fixa do motivo, e os detalhes. A passagem da automação gravada sem
  # frase (a automação passando para um agente de IA, Autonomia::Agents::PassarParaIa) lê a automação que está agindo.
  def colunas(conta, motivo, razao, detalhes)
    return colunas(conta, nil, *da_automacao(conta).values_at(:razao, :detalhes)) if automacao_sem_frase?(conta, motivo, razao)

    { razao: (razao.presence || fixa(conta, motivo))&.to_s&.truncate(RAZAO_MAXIMA), detalhes: detalhes.presence || {} }
  end

  def automacao_sem_frase?(conta, motivo, razao)
    motivo.to_s == AUTOMACAO && razao.blank? && da_automacao(conta).present?
  end

  # A frase fixa do motivo, no idioma da conta; nil para os motivos da pessoa.
  def fixa(conta, motivo)
    return unless FIXAS.include?(motivo.to_s)

    no_idioma(conta) { I18n.t("crm.passagens.razoes.#{motivo}") }
  end

  # O idioma da conta como o resto do painel o lê ('pt' é pt_BR, LOCALE_PREFERENCE_ALIASES).
  def no_idioma(conta, &)
    idioma = conta&.locale.to_s.presence || I18n.default_locale.to_s
    I18n.with_locale(LOCALE_PREFERENCE_ALIASES.fetch(idioma, idioma), &)
  end

  # O porquê que veio no pedido da Crm::Entrega (a IA da Atribuição: a explicação e o texto do gatilho que valia). Sem
  # frase, a fixa do motivo: a linha do tempo do card não sai mais vazia quando quem passou foi o robô. `gatilho` nil: o
  # pedido não veio da IA (sem detalhes); vazio: o funil sem gatilho escrito, que vale "o cliente pediu um atendente".
  Pedido = Struct.new(:conta, :motivo, :frase, :gatilho) do
    def razao
      frase.to_s.truncate(RAZAO_MAXIMA).presence || Crm::Passagens::Razao.fixa(conta, motivo)
    end

    def detalhes
      return if gatilho.nil?

      vazio = Crm::Passagens::Razao.no_idioma(conta) { I18n.t('crm.passagens.gatilho_vazio') }
      { 'gatilho' => gatilho.to_s.strip.truncate(GATILHO_MAXIMO).presence || vazio }
    end

    # Para Crm::Passagens.anotar e registrar!.
    def passagem = { razao: razao, detalhes: detalhes }

    # Para a marca (Crm::Entrega::Marca.marcar): o que a fila repassa à Entrega depois. Só o que veio no pedido.
    def marca = { razao: frase.to_s.truncate(RAZAO_MAXIMA).presence, gatilho: gatilho&.to_s&.truncate(GATILHO_MAXIMO) }
  end

  # A automação que está agindo agora, ou nil: a nova (Autonomia::Automacao::Ato, só durante o pedido do passo) ou a
  # antiga do Chatwoot (Current.executed_by). -> { razao:, detalhes: }
  def da_automacao(conta)
    nova = Autonomia::Automacao::Ato.automacao_id
    return no_idioma(conta) { automacao_nova(nova, Autonomia::Automacao::Ato.execucao_id) } if nova
    return no_idioma(conta) { automacao_antiga(Current.executed_by) } if Current.executed_by.is_a?(AutomationRule)

    nil
  end

  def automacao_nova(automacao_id, execucao_id)
    automacao = Autonomia::Automacao::Definicao.find_by(id: automacao_id)
    # O tipo do gatilho (`chave_gatilho`, ex.: 'conversa.criada'); `evento` é a chave de deduplicação (tipo:id:hora).
    gatilho = Autonomia::Automacao::Execucao.where(id: execucao_id).pick(:chave_gatilho) if execucao_id
    { razao: frase_da_automacao(automacao&.nome, gatilho),
      detalhes: { 'automacao_id' => automacao_id, 'execucao_id' => execucao_id, 'gatilho' => gatilho }.compact }
  end

  def automacao_antiga(regra)
    { razao: frase_da_automacao(regra.name, regra.event_name),
      detalhes: { 'automation_rule_id' => regra.id, 'gatilho' => regra.event_name } }
  end

  def frase_da_automacao(nome, gatilho)
    chave = gatilho.present? ? 'crm.passagens.razoes.automacao_com_gatilho' : 'crm.passagens.razoes.automacao'
    I18n.t(chave, nome: nome.to_s.truncate(120), gatilho: gatilho.to_s)
  end
end
