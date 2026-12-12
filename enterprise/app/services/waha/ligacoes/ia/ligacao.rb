# O lado Rails de uma ligação atendida pela agente de IA (#3530): banco, motor, ferramentas e custo. A Ponte chama tudo
# daqui fora do laço de eventos, numa thread (as conexões do ActiveRecord são por thread). Nada aqui fala com a OpenAI.
class Waha::Ligacoes::Ia::Ligacao
  Sessao = Autonomia::Agents::Voz::Sessao
  FEATURE = 'agente_voz'.freeze
  FALAS = 'falas_ao_vivo'.freeze
  # A ponte chegou ao fim da ligação (#3606): sem esta marca no registro encerrado, a ponte morreu antes (SemPonte).
  PONTE_FIM = 'ponte_fim'.freeze
  # Até quando a Ponte ainda espera as ferramentas no fim (#3642 A1); a margem cobre a gravação.
  TARDIOS_ATE = 'tardios_ate'.freeze
  MARGEM_DOS_TARDIOS = 15
  # A saudação quando a gaveta não tem uma (a mesma sugestão da tela).
  SAUDACAO = 'Oi! Aqui é %<nome>s, de %<empresa>s. Em que posso ajudar?'.freeze
  # A sugestão da página do agente, nos dois idiomas do painel (agents.json, SAUDACAO_PADRAO).
  SUGESTOES = [SAUDACAO, 'Hi! This is %<nome>s, from %<empresa>s. How can I help?'].freeze
  # A última mensagem da conversa que a instrução da ligação já leu (#3606 C4): o que chega depois vai para a voz durante a
  # ligação e, o que ficou sem resposta, para o turno de depois (Voz::DepoisDaLigacao).
  DESDE = 'mensagens_desde'.freeze
  MENSAGENS_POR_VEZ = 10
  # Com a flag, a ligação sai pelo GPT-Live (#3659); sem ela, pela Realtime.
  FLAG_DO_LIVE = 'agente_voz_live'.freeze
  # O motivo de o GPT-Live ter caído para a Realtime nesta ligação (#3673): conta quantas foram, e por quê.
  QUEDA_DO_LIVE = 'live_caiu_para_realtime'.freeze
  # A instrução da voz no GPT-Live (#3727), sem conteúdo: de onde veio a do agente (curada ou crua), os tokens de cada
  # seção e quanto saiu de cada uma para caber (Voz::Orcamento.registro).
  INSTRUCAO_DA_VOZ = 'instrucao_da_voz'.freeze
  # O agente com instrução de voz atende só no GPT-Live (#3642; na conta sem ele, nem é chamado: LigacoesDoAgente#voz_pronta?):
  # quando o Live não deu, a ligação segue tocando para a equipe, e o motivo fica aqui, para contar como o QUEDA_DO_LIVE.
  SO_NO_LIVE = 'live_nao_deu_tocou_para_a_equipe'.freeze
  # Em toda ligação do GPT-Live (#3714): os tokens da instrução que foi e a contagem da frase de conferência
  # (Agents::OrcamentoDeContexto::CONFERENCIA, 10 com o contador certo). A produção confere por SELECT, sem console.
  MEDIDA_DO_LIVE = 'instrucao_do_live'.freeze

  Chegada = Data.define(:itens, :quantas, :ultima_em)
  # As mensagens novas, ainda sem ler, e o que delas vai ser aberto agora ("uma foto"; nil sem nada a abrir, #3711).
  Novas = Data.define(:mensagens, :a_abrir)

  attr_reader :call, :agent, :chave

  # nil quando a agente não pode atender esta (a ligação parou de tocar, a conta perdeu a chave, a agente desligou ou
  # deixou de atender ligações, outra agente passou a responder pela conversa).
  def self.preparar(call_id, agent_id)
    call = Call.da_agente_de_voz.find_by(id: call_id)
    return if call.nil? || call.status != 'ringing'

    chave = Sessao.chave(call.account)
    agent = Waha::Ligacoes::Ia::Decisao.new(call).quem_atende
    return if chave.nil? || agent.nil? || agent.id != agent_id.to_i

    new(call, agent, chave)
  end

  def initialize(call, agent, chave)
    @call = call
    @agent = agent
    @chave = chave
    @ferramentas = Autonomia::Agents::Voz::Ferramentas.new(agent: agent, conversation: call.conversation, call: call)
    @custo = 0.0
    @live = call.account.feature_enabled?(FLAG_DO_LIVE)
    @so_no_live = Autonomia::Agents::Voz::Instrucao.voz?(agent)
    # O sotaque desta ligação (#3662), só no GPT-Live: decidido uma vez, para a saudação e a conversa saírem no mesmo.
    @sotaque = Autonomia::Agents::Voz::Sotaque.para(agent, call.conversation) if @live
  end

  # Decidido uma vez, ao preparar, para a ligação inteira (#3659).
  def live?
    @live
  end

  # O GPT-Live não deu (Ponte#saudar_pela_realtime): o resto da ligação, a sessão inclusive, sai pela Realtime. O agente
  # só do Live (SO_NO_LIVE) não cai: `live?` continua verdadeiro, e a Ponte deixa a ligação tocando para a equipe.
  def cair_para_a_realtime(motivo)
    return tocou_para_a_equipe(motivo) if @so_no_live

    @live = false
    @call.merge_meta!(QUEDA_DO_LIVE => motivo)
    Rails.logger.warn("[voz] GPT-Live caiu para a Realtime call=#{@call.id} motivo=#{motivo}")
  end

  # A classe do motor de voz desta ligação. A do GPT-Live lê a gem async (config/initializers/ponte_de_voz.rb): por isso
  # o nome dela só aparece aqui dentro, e não no corpo desta classe, que o web e o worker carregam.
  def motor_de_voz
    live? ? Waha::Ligacoes::Ia::MotorDeVoz::Live : Waha::Ligacoes::Ia::MotorDeVoz::Realtime
  end

  # O que o motor de voz precisa para configurar a sessão: quem fala, a instrução e as ferramentas. No GPT-Live as
  # ferramentas vão no formato do backend, com a instrução dele (`apoio`). O contratado com instrução de voz (#3642): a
  # voz recebe a dela, e o backend, a do WhatsApp inteira (Voz::Instrucao.partes e .do_apoio).
  def sessao
    @vista = @call.conversation.messages.maximum(:id).to_i
    @call.merge_meta!(DESDE => @vista)
    partes = Autonomia::Agents::Voz::Instrucao.partes(agent: @agent, conversation: @call.conversation)
    return { agent: @agent, instrucoes: Autonomia::Agents::Voz::Instrucao.juntar(partes), ferramentas: @ferramentas.schemas } unless live?

    { agent: @agent, instrucoes: instrucao_do_live(partes), ferramentas: @ferramentas.schemas_do_apoio,
      apoio: Autonomia::Agents::Voz::Instrucao.do_apoio(partes) }
  end

  # A da voz tem teto (#3673), e é montada por orçamento (#3727): o que não cabe sai dela e fica só com o backend, que
  # recebe a instrução inteira. O registro vai ao meta da call em toda ligação, coubesse ou não.
  def instrucao_do_live(partes)
    instrucao, registro = Autonomia::Agents::Voz::Orcamento.caber(partes) do |cabem|
      Autonomia::Agents::Voz::Instrucao.do_live(Autonomia::Agents::Voz::Instrucao.juntar(cabem), @sotaque)
    end
    medida = { 'tokens' => registro.dig('tokens', 'total'), 'conferencia' => Autonomia::Agents::OrcamentoDeContexto.conferencia }
    # Em sombra (#3729): se havia versão de voz preparada para a instrução de agora. A ligação ainda não a usa.
    registro = registro.merge('preparada' => Autonomia::Agents::Voz::Preparo.na_ligacao(@agent)).compact
    @call.merge_meta!(MEDIDA_DO_LIVE => medida, INSTRUCAO_DA_VOZ => registro)
    Rails.logger.info("[voz] instrução do Live call=#{@call.id} origem=#{registro['origem']} cabe=#{registro['cabe']} " \
                      "cabe_no_live=#{registro['cabe_no_live']} tokens=#{registro['tokens']} cortes=#{registro['cortes']}")
    instrucao
  end

  def saudacao
    gravada = @agent.ligacoes&.dig('greeting').to_s.squish.presence
    gravada = nil if gravada && sugestao_com_a_conta?(gravada)
    gravada || format(SAUDACAO, nome: @agent.name, empresa: empresa)
  end

  # O agente contratado fala em nome da corretora que o contratou, não da conta (#3759).
  def empresa
    @agent.marca_do_contratado&.dig('nome_corretora').presence || @call.account.name
  end

  # Até o #3797 a página do agente sugeria, ao contratado, a saudação com o nome da conta ("de Hub2you"), e quem salvou
  # sem mexer gravou esse texto. A sugestão antiga, igualzinha, não é escolha de ninguém: vale o padrão, com a corretora.
  # O texto que a pessoa escreveu, mesmo citando a conta, continua valendo.
  def sugestao_com_a_conta?(texto)
    return false if @agent.marca_do_contratado.blank? || empresa == @call.account.name

    SUGESTOES.any? { |modelo| texto == format(modelo, nome: @agent.name, empresa: @call.account.name) }
  end

  # A saudação na voz do GPT-Live (#3659): o clipe guardado, ou gravado agora, e cobrado, se ainda não há um. O clipe é
  # do sotaque desta ligação (#3662): a primeira ligação de cada região grava o dela enquanto toca.
  def saudacao_gravada(texto)
    gravada = Waha::Ligacoes::Ia::SaudacaoGravada.new(agent: @agent, chave: @chave, texto: texto, sotaque: @sotaque)
    gravada.audio.tap { custo(Autonomia::Agents::Voz::SessaoLive::MODELO, { 'seconds' => gravada.segundos }) if gravada.segundos }
  end

  # Atender, o endereço do áudio, se o motor ainda tem a ligação e desligar são do Waha::Ligacoes::Ia::Atendimento (WAHA ou
  # porta oficial). `nao_falou`: atendeu no registro, mas o áudio não abriu, e a ligação fecha como não atendida.
  delegate :atender, :endereco_do_audio, :em_curso_no_motor?, :desligar, :nao_falou, to: :atendimento

  # O que o cliente e a agente disseram, para o cartão "ao vivo" da ligação (contrato §5). Não vira nota na conversa.
  def fala(lado, texto, segundos)
    texto = texto.to_s.squish
    return if texto.empty?

    @call.with_lock do
      falas = Array(@call.meta.to_h[FALAS]) + [{ 'lado' => lado, 'texto' => texto, 't' => segundos }]
      @call.update!(meta: (@call.meta || {}).merge(FALAS => falas))
    end
    @call.broadcast_voice_call_event('fala', streams: Crm::Access::CallStreams.do_conteudo(@call.conversation),
                                             lado: lado, texto: texto, t: segundos)
  end

  # As mensagens que o cliente mandou desde a última olhada, ainda sem ler: uma consulta pelo índice da conversa. Junto,
  # o que delas vai ser aberto agora (Voz::ChegouNaLigacao.a_abrir): a Ponte avisa a voz antes da leitura, que pode
  # levar até ~20 s (#3711).
  def mensagens_novas
    novas = @call.conversation.messages.incoming.where(private: false).where('messages.id > ?', @vista.to_i)
                 .includes(:attachments).reorder(:id).limit(MENSAGENS_POR_VEZ).to_a
    return Novas.new(mensagens: [], a_abrir: nil) if novas.empty?

    @vista = novas.last.id
    Novas.new(mensagens: novas, a_abrir: a_abrir(novas))
  end

  # Sem saber o que abrir, a ponte só não avisa antes: as mensagens seguem para a leitura, que já passou do @vista.
  def a_abrir(novas)
    Autonomia::Agents::Voz::ChegouNaLigacao.a_abrir(novas, agent: @agent, live: live?)
  rescue StandardError => e
    Rails.logger.warn("[voz] não soube o que abrir call=#{@call.id} #{e.class}")
    nil
  end

  # A leitura das mensagens novas: os itens da Realtime (Voz::ChegouNaLigacao), quantas eram e quando chegou a última
  # (#3642 M2: a ponte espera a sequência de fotos acabar para a voz comentar uma vez só). A leitura de mídia que faltar
  # acontece aqui, fora do laço.
  def ler(novas)
    mensagens = novas.mensagens
    return Chegada.new(itens: [], quantas: 0, ultima_em: nil) if mensagens.empty?

    Chegada.new(itens: mensagens.flat_map { |mensagem| itens_da(mensagem) }, quantas: mensagens.size, ultima_em: mensagens.last.created_at)
  end

  # O que a agente mandou por escrito nesta ligação chegou, foi visto ou ficou para trás (#3642 M2, Voz::EntregaNaLigacao).
  def entregas
    (@entrega ||= Autonomia::Agents::Voz::EntregaNaLigacao.new(@call)).novidades
  end

  # A mensagem que não deu para ler (o arquivo sumiu, o banco falhou) fica de fora, no log: as outras seguem, e o texto
  # a responde depois da ligação. A que trazia anexo vira o aviso de que não abriu (#3711): a voz já disse que chegou e
  # que ia ver, e assim pede o dado falado em vez de ficar sem resposta.
  def itens_da(mensagem)
    Autonomia::Agents::Voz::ChegouNaLigacao.itens(mensagem, agent: @agent, live: live?)
  rescue StandardError => e
    Rails.logger.warn("[voz] mensagem não chegou à ligação call=#{@call.id} message=#{mensagem.id} #{e.class}")
    nao_abriu = Autonomia::Agents::Voz::DocumentoNaLigacao::REGRAS[:sem_leitura]
    mensagem.attachments.any? ? [Autonomia::Agents::Voz::ChegouNaLigacao.sistema(nao_abriu)] : []
  end

  # A ligação terminou bem (a agente se despediu ou o cliente desligou): o turno de depois manda por escrito o combinado e
  # responde o que o cliente escreveu durante ela. O fim ruim pede o turno pelo FimRuim.
  def depois
    Autonomia::Agents::Voz::DepoisDaLigacao.pedir(@call)
  end

  def custo(modelo, usage)
    return if usage.blank?

    evento = Crm::Ai::UsageRecorder.record(account: @call.account, feature: FEATURE, model: modelo, usage: usage, agent: @agent)
    @custo += evento.cost_estimate.to_f if evento
  end

  # O total da ligação, junto do registro (contrato §10; o detalhe fica em Gestão de IA, por agente), e a marca de que a
  # ponte chegou ao fim dela.
  def fechar_na_ponte
    @call.with_lock { @call.update!(meta: (@call.meta || {}).merge('custo_ia' => @custo.round(6), PONTE_FIM => true)) }
  end

  def executar(nome, argumentos, call_id)
    @ferramentas.executar(nome, argumentos, call_id: call_id)
  end

  # A janela, o teto e se a ferramenta escreve (Voz::Ferramentas#espera), para a espera dela na Ponte (#3642 A1).
  def espera_da_ferramenta(nome)
    @ferramentas.espera(nome)
  end

  # O que as ferramentas devolveram depois que a agente deixou de esperar, e o que nem chegou a voltar (#3642 A1): o
  # turno de depois (Voz::DepoisDaLigacao) manda por escrito, sem chamar a ferramenta de novo.
  # Enquanto a Ponte espera as ferramentas no fim, a varredura (SemPonte) não pede o turno de depois nem o fim ruim:
  # eles sairiam sem os resultados.
  def esperar_tardios(segundos)
    @call.merge_meta!(TARDIOS_ATE => Time.zone.now.to_i + segundos + MARGEM_DOS_TARDIOS)
  end

  def guardar_tardios(tardios)
    @call.merge_meta!(Waha::Ligacoes::Ia::EsperaDaFerramenta::TARDIOS => tardios)
    Rails.logger.info("[voz] resultados tardios guardados call=#{@call.id} #{tardios.pluck('estado').tally}")
  end

  # A OpenAI recusou a saudação por falta de crédito ou chave inválida (Voz::Parada): a página da agente mostra que ela
  # está parada, e a linha da ligação na conversa diz por que ela não atendeu. A ligação segue tocando para a equipe.
  def nao_pode_atender(motivo)
    Autonomia::Agents::Voz::Parada.marcar(@call.account_id, motivo)
    self.class.contar_que_nao_atendeu(@call, @agent, motivo)
  end

  def saudacao_deu_certo
    Autonomia::Agents::Voz::Parada.limpar(@call.account_id)
  end

  # A ligação que a agente de IA atendeu, já terminada, com as falas guardadas (#3606): o resumo sai delas, sem a
  # gravação. A que ainda está em curso ganharia um resumo do começo, e o fim (Fim.pedir_o_resumo_das_falas) não pediria outro.
  def self.terminou_com_falas?(call)
    meta = call.meta.to_h
    call.terminal? && meta[Waha::Ligacoes::Ia::Atendimento::MARCA].present? && meta[FALAS].present?
  end

  def self.contar_que_nao_atendeu(call, agent, motivo)
    Waha::Ligacoes::LinhaDaConversa.acrescentar!(call.inbox, call.provider_call_id,
                                                 'ia_nao_atendeu' => { 'nome' => agent.name, 'motivo' => motivo, 'agente_id' => agent.id })
  end

  # A ligação terminou mal (#3606): a equipe recebe a nota com o motivo e o próximo passo (chamar o cliente por escrito)
  # e é avisada pelo mesmo caminho do texto (Voz::AvisoAEquipe). Ver Ia::FimRuim.
  def fim_ruim(motivo)
    Waha::Ligacoes::Ia::FimRuim.avisar!(call: @call, agent: @agent, motivo: motivo)
  end

  private

  def tocou_para_a_equipe(motivo)
    @call.merge_meta!(SO_NO_LIVE => motivo)
    Rails.logger.warn("[voz] GPT-Live não deu, a ligação segue para a equipe call=#{@call.id} motivo=#{motivo}")
  end

  def atendimento
    @atendimento ||= Waha::Ligacoes::Ia::Atendimento.new(call: @call, agent: @agent)
  end
end
