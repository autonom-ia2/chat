# O que a linha e a gaveta "Ligações" da página do agente precisam saber (#3530). nil sem a flag `agente_de_voz` ou sem a
# `ligacoes_no_painel`: sem esta, a caixa não tem a aba Ligações, e a linha mandaria a pessoa a um ajuste que não existe.
#
# - `regra`: o `config['calls']` completo (Autonomia::Agents::LigacoesDoAgente), ou nil se nunca ativou;
# - `canal`: a caixa em que o agente atende primeiro e que recebe ligação (a WAHA com "Atender ligações pelo painel", ou,
#   com a porta oficial na conta, a da API oficial com as ligações ligadas, #3759), ou, sem nenhuma assim, a primeira em
#   que ele atende primeiro, com `recebe_ligacao: false`. nil sem caixa. Traz `com_horario` (a caixa tem horário da
#   equipe: sem ele, a gaveta mostra uma regra só, que vale a qualquer hora), `oficial` (caixa da API oficial em que a
#   porta atende: o caminho é a aba Ligações dela), `teto_de_toques` (na caixa oficial, a agente atende no máximo aos
#   PortaOficial::TETO_DO_TOQUE, ou a Meta derruba a ligação: a linha e a gaveta não prometem mais toques; nil nas
#   outras), `pausado` (a caixa oficial com as ligações ligadas e "Receber ligações" desligado), `coexistencia` (com a
#   porta na conta, a caixa da API oficial que também está no app WhatsApp Business: ali a Meta não deixa atender
#   ligações) e `sem_porta` (com a porta na conta, outro WhatsApp oficial em que ela não atende: sem as ligações na
#   conta ou de outro provedor; quem libera é a plataforma);
# - `porta_oficial`: a conta atende ligações da API oficial (Whatsapp::Ligacoes::PortaOficial.na_conta?). A linha diz
#   então que o WhatsApp da API oficial também recebe ligações;
# - `porta_fora`: a porta oficial está fora do ar agora (Whatsapp::Ligacoes::SaudeDaPorta, #3759): as ligações da API
#   oficial tocam para a equipe até ela voltar, e a linha diz isso;
# - `chave_propria`: a conta tem a chave de IA dela (`crm_kanban_ai`). A voz nunca usa a chave da plataforma;
# - `voz`: 'feminina' ou 'masculina' quando já escolhida (`config['voice']`); nil = escolhida na primeira ligação;
# - `atende`: o agente está atendendo cliente agora (`atende_cliente?`). Desligado no topo da página, a ponte não o chama
#   (Waha::Ligacoes::Ia::Decisao), e a linha não pode dizer que ele atende;
# - `parada`: 'sem_credito' ou 'chave_invalida' quando a OpenAI recusou a última ligação (Voz::Parada), senão nil;
# - `sotaques`: os sotaques que a conta pode escolher (Voz::Sotaque::ESCOLHIVEIS), na ordem da lista; nil sem a flag do
#   GPT-Live (`agente_voz_live`), e a gaveta não mostra a escolha do sotaque (#3662);
# - `pronta`: a instrução cabe inteira na ligação (LigacoesDoAgente#voz_pronta?). false só no contratado que ainda não
#   tem a instrução de voz dele, ou na conta sem o GPT-Live, o único motor em que ela atende: a gaveta deixa configurar,
#   e a linha diz que ele começa a atender quando ela ficar pronta (#3642);
# - `falta`: por que ele ainda não atende, com `pronta: false` (nil com ela). 'corretora' sem o nome da corretora: a
#   instrução de voz nem se monta (Contratados::DadosIncompletos), e quem resolve é a pessoa, em "Nome e jeito de falar".
#   'preparo' no resto (a instrução de voz ou o GPT-Live, que só a plataforma resolve). A linha e a gaveta mostram o
#   caminho certo para cada um (#3845).
module Autonomia::Agents::LigacoesNaTela
  FLAG = 'agente_de_voz'.freeze
  FLAG_DO_LIVE = 'agente_voz_live'.freeze

  module_function

  # `conta`: o que é da conta (`da_conta`), lido uma vez por resposta. A lista de agentes passa o mesmo para todos.
  # A Lia, por ora, não tem ligação (#3642): nil, como sem as flags.
  def para(agent, conta: da_conta(agent.account))
    return if conta.nil? || !agent.ligacao_permitida?

    pronta = agent.voz_pronta?
    { 'regra' => agent.ligacoes, 'canal' => canal(agent, porta: conta['porta_oficial']), 'chave_propria' => conta['chave_propria'],
      'voz' => voz(agent), 'atende' => agent.atende_cliente?, 'parada' => conta['parada'], 'sotaques' => conta['sotaques'],
      'pronta' => pronta, 'falta' => (falta(agent) unless pronta), 'porta_oficial' => conta['porta_oficial'],
      'porta_fora' => conta['porta_fora'] }
  end

  # Só o contratado fica sem a voz pronta (LigacoesDoAgente#voz_pronta?). O nome da corretora vem antes: com ele, a
  # pessoa ainda pode esperar o preparo; sem ele, nada anda.
  def falta(agent)
    marca = Autonomia::Agents::Contratados.marca(agent).to_h
    # Os dois campos que Contratados::Instrucao exige; os dois se escrevem em "Nome e jeito de falar".
    %w[nome_agente nome_corretora].any? { |campo| marca[campo].to_s.strip.empty? } ? 'corretora' : 'preparo'
  end

  # nil sem as flags: nada é lido. Com elas, a chave e a parada da conta (Redis e hook) uma vez.
  def da_conta(account)
    # As ligações do WhatsApp moram no Enterprise (Waha::Ligacoes), como a aba da caixa (_inbox.json.jbuilder).
    return unless ChatwootApp.enterprise?
    return unless account.feature_enabled?(FLAG) && account.feature_enabled?(Waha::Ligacoes::Chave::FLAG)

    porta = Whatsapp::Ligacoes::PortaOficial.na_conta?(account)
    { 'chave_propria' => chave_propria?(account), 'parada' => Autonomia::Agents::Voz::Parada.motivo(account.id),
      'sotaques' => (Autonomia::Agents::Voz::Sotaque::ESCOLHIVEIS if account.feature_enabled?(FLAG_DO_LIVE)),
      'porta_oficial' => porta, 'porta_fora' => porta && !Whatsapp::Ligacoes::SaudeDaPorta.no_ar? }
  end

  # Sobre os vínculos já carregados (a lista os traz com `agent_inboxes: { inbox: :channel }`): sem consulta por agente.
  # `porta`: a conta atende ligações da API oficial (`da_conta`).
  def canal(agent, porta: false)
    caixas = portas(agent, porta: porta)
    que_liga = caixas.find { |inbox| recebe_ligacao?(inbox, porta: porta) }
    # Nenhuma liga: a caixa WhatsApp que pode ligar vem primeiro, porque é nela que a pessoa liga as ligações.
    caixa = que_liga || caixas.find { |inbox| whatsapp?(inbox, porta: porta) } || caixas.first
    return if caixa.nil?

    { 'id' => caixa.id, 'nome' => caixa.name, 'recebe_ligacao' => que_liga.present?,
      'com_horario' => caixa.working_hours_enabled? }.merge(tipo(caixa, porta: porta))
  end

  # O que decide o caminho da linha quando a caixa não recebe: a aba Ligações dela (WAHA ou API oficial) ou, em
  # coexistência, outro WhatsApp.
  def tipo(caixa, porta:)
    oficial = oficial?(caixa, porta: porta)
    { 'whatsapp' => whatsapp?(caixa, porta: porta), 'oficial' => oficial,
      'teto_de_toques' => (Whatsapp::Ligacoes::PortaOficial::TETO_DO_TOQUE / Waha::Ligacoes::Ia::Decisao::SEGUNDOS_POR_TOQUE if oficial),
      'pausado' => oficial && caixa.channel.voice_enabled? && !caixa.channel.inbound_calls_enabled? }
      .merge(fora_da_porta(caixa, porta: porta, oficial: oficial))
  end

  # Com a porta na conta, o WhatsApp da API oficial em que ela não atende: em coexistência, ou sem as ligações liberadas.
  def fora_da_porta(caixa, porta:, oficial:)
    fora = porta == true && !oficial && caixa.channel.is_a?(Channel::Whatsapp)
    coexistencia = fora && caixa.channel.coexistencia?
    { 'coexistencia' => coexistencia, 'sem_porta' => fora && !coexistencia }
  end

  # A lista já traz caixa e canal; na página (show) o Preloader os carrega de uma vez (e pula o que já veio). Com a porta,
  # a conta dos canais da API oficial também (Channel::Whatsapp#voice_available? lê as flags dela).
  def portas(agent, porta: false)
    vinculos = agent.agent_inboxes.select { |vinculo| vinculo.deleted_at.nil? && vinculo.porta? }.sort_by(&:id)
    ActiveRecord::Associations::Preloader.new(records: vinculos, associations: { inbox: :channel }).call
    caixas = vinculos.map(&:inbox)
    carregar_as_contas(caixas) if porta == true
    caixas
  end

  # A conta da requisição (Current.account) serve a todos os canais: a lista não relê a conta a cada agente.
  def carregar_as_contas(caixas)
    oficiais = caixas.map(&:channel).grep(Channel::Whatsapp)
    return if oficiais.empty?

    ActiveRecord::Associations::Preloader.new(records: oficiais, associations: :account, available_records: [Current.account].compact).call
  end

  # A WAHA com a chave ligada, ou a da API oficial em que a porta atende uma ligação que chega agora
  # (Whatsapp::Ligacoes::PortaOficial.atende? e, antes dele, o "Receber ligações" da caixa).
  def recebe_ligacao?(inbox, porta: false)
    return true if Waha::Ligacoes::Caixa.ligada?(inbox)

    oficial?(inbox, porta: porta) && inbox.channel.voice_enabled? && inbox.channel.inbound_calls_enabled?
  end

  # A caixa em que a pessoa liga as ligações: a WAHA, ou a da API oficial em que a porta pode atender.
  def whatsapp?(inbox, porta: false)
    inbox.channel.try(:waha_provider?) == true || oficial?(inbox, porta: porta)
  end

  # Caixa da API oficial em que a porta atende assim que as ligações estiverem ligadas nela (Cloud, ligações na conta,
  # sem coexistência).
  def oficial?(inbox, porta: false)
    porta == true && inbox.channel.is_a?(Channel::Whatsapp) && inbox.channel.voice_available?
  end

  def voz(agent)
    voz = agent.config.to_h['voice']
    voz if Autonomia::Agents::Config::VOICE_BY_GENDER.key?(voz)
  end

  def chave_propria?(account)
    Crm::Ai::CredentialResolver.new(account: account).resolve&.dig(:source) == :hook
  end
end
