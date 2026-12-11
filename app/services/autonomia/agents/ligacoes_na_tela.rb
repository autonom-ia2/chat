# O que a linha e a gaveta "Ligações" da página do agente precisam saber (#3530). nil sem a flag `agente_de_voz` ou sem a
# `ligacoes_no_painel`: sem esta, a caixa não tem a aba Ligações, e a linha mandaria a pessoa a um ajuste que não existe.
#
# - `regra`: o `config['calls']` completo (Autonomia::Agents::LigacoesDoAgente), ou nil se nunca ativou;
# - `canal`: a caixa em que o agente atende primeiro e que recebe ligação (a WAHA com "Atender ligações pelo painel"),
#   ou, sem nenhuma assim, a primeira em que ele atende primeiro, com `recebe_ligacao: false`. nil sem caixa. Traz
#   `com_horario` (a caixa tem horário da equipe: sem ele, a gaveta mostra uma regra só, que vale a qualquer hora);
# - `chave_propria`: a conta tem a chave de IA dela (`crm_kanban_ai`). A voz nunca usa a chave da plataforma;
# - `voz`: 'feminina' ou 'masculina' quando já escolhida (`config['voice']`); nil = escolhida na primeira ligação;
# - `atende`: o agente está atendendo cliente agora (`atende_cliente?`). Desligado no topo da página, a ponte não o chama
#   (Waha::Ligacoes::Ia::Decisao), e a linha não pode dizer que ele atende;
# - `parada`: 'sem_credito' ou 'chave_invalida' quando a OpenAI recusou a última ligação (Voz::Parada), senão nil;
# - `sotaques`: os sotaques que a conta pode escolher (Voz::Sotaque::ESCOLHIVEIS), na ordem da lista; nil sem a flag do
#   GPT-Live (`agente_voz_live`), e a gaveta não mostra a escolha do sotaque (#3662);
# - `pronta`: a instrução cabe inteira na ligação (LigacoesDoAgente#voz_pronta?). false só no contratado que ainda não
#   tem a instrução de voz dele, ou na conta sem o GPT-Live, o único motor em que ela atende: a gaveta deixa configurar,
#   e a linha diz que ele começa a atender quando ela ficar pronta (#3642).
module Autonomia::Agents::LigacoesNaTela
  FLAG = 'agente_de_voz'.freeze
  FLAG_DO_LIVE = 'agente_voz_live'.freeze

  module_function

  # `conta`: o que é da conta (`da_conta`), lido uma vez por resposta. A lista de agentes passa o mesmo para todos.
  # A Lia, por ora, não tem ligação (#3642): nil, como sem as flags.
  def para(agent, conta: da_conta(agent.account))
    return if conta.nil? || !agent.ligacao_permitida?

    { 'regra' => agent.ligacoes, 'canal' => canal(agent), 'chave_propria' => conta['chave_propria'], 'voz' => voz(agent),
      'atende' => agent.atende_cliente?, 'parada' => conta['parada'], 'sotaques' => conta['sotaques'],
      'pronta' => agent.voz_pronta? }
  end

  # nil sem as flags: nada é lido. Com elas, a chave e a parada da conta (Redis e hook) uma vez.
  def da_conta(account)
    # As ligações do WhatsApp moram no Enterprise (Waha::Ligacoes), como a aba da caixa (_inbox.json.jbuilder).
    return unless ChatwootApp.enterprise?
    return unless account.feature_enabled?(FLAG) && account.feature_enabled?(Waha::Ligacoes::Chave::FLAG)

    { 'chave_propria' => chave_propria?(account), 'parada' => Autonomia::Agents::Voz::Parada.motivo(account.id),
      'sotaques' => (Autonomia::Agents::Voz::Sotaque::ESCOLHIVEIS if account.feature_enabled?(FLAG_DO_LIVE)) }
  end

  # Sobre os vínculos já carregados (a lista os traz com `agent_inboxes: { inbox: :channel }`): sem consulta por agente.
  def canal(agent)
    caixas = portas(agent)
    que_liga = caixas.find { |inbox| recebe_ligacao?(inbox) }
    # Nenhuma liga: a caixa WhatsApp vem primeiro, porque é nela que a pessoa liga as ligações.
    caixa = que_liga || caixas.find { |inbox| inbox.channel.try(:waha_provider?) } || caixas.first
    return if caixa.nil?

    { 'id' => caixa.id, 'nome' => caixa.name, 'recebe_ligacao' => que_liga.present?,
      'whatsapp' => caixa.channel.try(:waha_provider?) == true, 'com_horario' => caixa.working_hours_enabled? }
  end

  # A lista já traz caixa e canal; na página (show) o Preloader os carrega de uma vez (e pula o que já veio).
  def portas(agent)
    vinculos = agent.agent_inboxes.select { |vinculo| vinculo.deleted_at.nil? && vinculo.porta? }.sort_by(&:id)
    ActiveRecord::Associations::Preloader.new(records: vinculos, associations: { inbox: :channel }).call
    vinculos.map(&:inbox)
  end

  def recebe_ligacao?(inbox)
    Waha::Ligacoes::Caixa.ligada?(inbox)
  end

  def voz(agent)
    voz = agent.config.to_h['voice']
    voz if Autonomia::Agents::Config::VOICE_BY_GENDER.key?(voz)
  end

  def chave_propria?(account)
    Crm::Ai::CredentialResolver.new(account: account).resolve&.dig(:source) == :hook
  end
end
