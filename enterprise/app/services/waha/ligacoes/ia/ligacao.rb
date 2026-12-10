# O lado Rails de uma ligação atendida pela agente de IA (#3530): banco, motor, ferramentas e custo. A Ponte chama tudo
# daqui fora do laço de eventos, numa thread (as conexões do ActiveRecord são por thread). Nada aqui fala com a OpenAI.
class Waha::Ligacoes::Ia::Ligacao
  Sessao = Autonomia::Agents::Voz::Sessao
  FEATURE = 'agente_voz'.freeze
  FALAS = 'falas_ao_vivo'.freeze
  # A ponte chegou ao fim da ligação (#3606): sem esta marca no registro encerrado, a ponte morreu antes (SemPonte).
  PONTE_FIM = 'ponte_fim'.freeze
  # A saudação quando a gaveta não tem uma (a mesma sugestão da tela).
  SAUDACAO = 'Oi! Aqui é %<nome>s, de %<empresa>s. Em que posso ajudar?'.freeze

  attr_reader :call, :agent, :chave

  # nil quando a agente não pode atender esta (a ligação parou de tocar, a conta perdeu a chave, a agente desligou ou
  # deixou de atender ligações, outra agente passou a responder pela conversa).
  def self.preparar(call_id, agent_id)
    call = Call.waha.find_by(id: call_id)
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
    @ferramentas = Autonomia::Agents::Voz::Ferramentas.new(agent: agent, conversation: call.conversation)
    @custo = 0.0
  end

  def sessao
    instrucoes = Autonomia::Agents::Voz::Instrucao.para(agent: @agent, conversation: @call.conversation)
    Sessao.configurar(agent: @agent, instrucoes: instrucoes, ferramentas: @ferramentas.schemas)
  end

  def saudacao
    @agent.ligacoes&.dig('greeting').presence || format(SAUDACAO, nome: @agent.name, empresa: @call.account.name)
  end

  def atender
    atendimento.atender
  end

  def endereco_do_audio
    atendimento.endereco_do_audio
  end

  def em_curso_no_motor?
    atendimento.em_curso_no_motor?
  end

  def desligar(motivo)
    atendimento.desligar(motivo)
  end

  # Atendeu no registro, mas o áudio não abriu: a ligação fecha como não atendida.
  def nao_falou(motivo)
    atendimento.nao_falou(motivo)
  end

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

  def atendimento
    @atendimento ||= Waha::Ligacoes::Ia::Atendimento.new(call: @call, agent: @agent)
  end
end
