# Passar a ligação da caixa WAHA para um colega (#3512, motor c2y-calls-3). Contrato: comentário da #3512, seções 5,
# 7 e 9. O motor só põe em espera, recebe o colega como lado extra e troca os lados; o resto mora aqui, em
# `call.meta['passagem']`, sob a trava da linha do `Call`:
#   id, de (quem passou), de_nome, para (ids que veem o cartão tocar), modo (direto | falar_antes),
#   fase (tocando → conectando → falando → trocando), aceito_por, aceito_nome, rodada (nil | quem_passou | livres)
#
# - Passar: o cliente vai para a música e o cartão toca só para o colega (voice_call.passagem, tipo "chegou").
# - Atender: o colega recebe o endereço do áudio como lado extra; conectou, no direto a troca sai na hora, e no falar
#   antes quem passou decide ("Passar a ligação para Bruno").
# - Toda passagem acaba: colega não atendeu em 30 s, tocou em "Agora não", ou o áudio dele não conectou em 10 s → o
#   cliente volta para quem passou (`resume`), com uma linha dizendo por quê.
# - Quem passou sumiu (aba fechada, internet caiu) quando a passagem falha: a ligação toca de novo para ele (30 s),
#   depois para todos os livres da caixa, o sugerido primeiro (60 s). Sem ninguém, o painel encerra (regra do Rodrigo).
# O motor é chamado sem a trava (pode levar segundos); a fase "trocando" impede que outro aviso desfaça a troca no meio.
class Waha::Ligacoes::Passagem
  CHAVE = 'passagem'.freeze
  MODOS = %w[direto falar_antes].freeze
  PARA_ATENDER = 30.seconds
  PARA_CONECTAR = 10.seconds
  # Quem passou sumiu: quanto tempo toca para ele, e depois para os livres.
  RODADAS = { 'quem_passou' => 30.seconds, 'livres' => 60.seconds }.freeze
  # O fim que o painel dá quando ninguém pegou a ligação que estava na música (mesmo nome do motor).
  SEM_NINGUEM = 'hold_abandoned'.freeze

  # O colega deixou de estar livre entre a lista e o toque: a lista abre de novo.
  ColegaOcupado = Class.new(StandardError)
  # A passagem já mudou (acabou, outro atendeu, venceu): o cartão segue o aviso que chega pelo ActionCable.
  Mudou = Class.new(StandardError)

  def self.de(call)
    call.meta.to_h[CHAVE]
  end

  def self.em_andamento?(call)
    de(call).present?
  end

  # Para quem a passagem desta ligação está tocando agora (conta como ocupado na lista de colegas).
  def self.para_quem_toca(call)
    passagem = de(call).to_h
    passagem['fase'] == 'tocando' ? Array(passagem['para']) : [passagem['aceito_por']].compact
  end

  # O `call.status` do motor durante a ligação (Waha::Ligacoes::Status): o colega que caiu no falar antes desfaz a
  # passagem; a música própria que faltou no motor é enviada de novo.
  def self.do_motor(call, evento)
    Waha::Ligacoes::Musica.new(call.inbox).reenviar_depois if evento['music'] == 'fallback'
    passagem = de(call)
    return unless passagem && passagem['fase'] == 'falando' && evento['sideAttached'] == false

    new(call: call).desfazer('saiu', passagem['id'])
  end

  def initialize(call:, agent: nil, motor: nil)
    @call = call
    @agent = agent
    @motor = motor || Waha::Ligacoes::Motor.new(call.inbox)
  end

  # Quem está com a ligação passa para `colega` (um User da conta).
  def iniciar(colega, modo)
    raise ArgumentError, 'modo' unless MODOS.include?(modo)

    passagem = abrir!(colega, modo)
    begin
      espera.segurar
    rescue StandardError
      tirar!(passagem['id'])
      raise
    end
    avisar_chegada(passagem)
    agendar(passagem, PARA_ATENDER)
  end

  # O colega atendeu: o endereço do áudio dele, como lado extra.
  def aceitar
    passagem = mudar!(fases: %w[tocando]) do |atual|
      raise Mudou, 'not for this agent' unless atual['para'].include?(@agent.id)

      atual.merge('fase' => 'conectando', 'aceito_por' => @agent.id, 'aceito_nome' => @agent.available_name)
    end
    avisar(passagem['para'] - [@agent.id], 'atendida', colega: @agent.available_name)
    agendar(passagem, PARA_CONECTAR)
    espera.endereco_do_lado
  end

  # O áudio do colega conectou. No direto (e no resgate), a ligação passa já; no falar antes, os dois conversam.
  def conectou
    atual = mudar!(fases: %w[conectando]) do |passagem|
      raise Mudou, 'not for this agent' unless passagem['aceito_por'] == @agent.id

      passagem.merge('fase' => passagem['modo'] == 'direto' ? 'trocando' : 'falando')
    end
    return trocar(atual) if atual['fase'] == 'trocando'

    avisar([atual['de']], 'falando', colega: atual['aceito_nome'])
  end

  # Falar antes: quem passou toca em "Passar a ligação para Bruno".
  def concluir
    atual = mudar!(fases: %w[falando]) do |passagem|
      raise Mudou, 'not the one who passed' unless passagem['de'] == @agent.id

      passagem.merge('fase' => 'trocando')
    end
    trocar(atual)
  end

  # O colega tocou em "Agora não" (ou o áudio dele não abriu). No resgate, só sai da lista de quem vê tocar.
  def recusar
    passagem = Waha::Ligacoes::Passagem.de(@call)
    raise Mudou, 'no passagem' unless passagem && (passagem['para'].include?(@agent.id) || passagem['aceito_por'] == @agent.id)
    return sair_do_resgate(passagem) if passagem['rodada'].present? && passagem['fase'] == 'tocando'

    desfazer(passagem['fase'] == 'tocando' ? 'nao_pode' : 'saiu', passagem['id'])
  end

  # Quem passou desistiu ("Voltar para o cliente").
  def cancelar
    passagem = Waha::Ligacoes::Passagem.de(@call)
    raise Mudou, 'no passagem' if passagem.nil? || passagem['fase'] == 'trocando'
    raise Mudou, 'not the one who passed' unless @call.accepted_by_agent_id == @agent.id

    desfazer('cancelou', passagem['id'])
  end

  # O tempo de uma fase acabou (PassagemJob). Só age se a passagem ainda for a mesma e estiver na mesma fase.
  def venceu(id, fase)
    passagem = Waha::Ligacoes::Passagem.de(@call)
    return unless @call.in_progress? && passagem && passagem['id'] == id && passagem['fase'] == fase
    return proxima_rodada(passagem, id) if passagem['rodada'].present?

    desfazer(fase == 'tocando' ? 'nao_atendeu' : 'saiu', id)
  end

  # A passagem acabou sem a troca: quem recebia vê que voltou; o cliente volta para quem passou, se ele ainda estiver.
  def desfazer(motivo, id)
    passagem = tirar!(id)
    return if passagem.nil?

    avisar(destinatarios(passagem), 'desfeita', motivo: motivo)
    return proxima_rodada(passagem) if passagem['rodada'].present?
    return resgatar(passagem, 'quem_passou') unless espera.principal_no_audio?

    devolver_a_quem_passou(passagem, motivo)
  end

  private

  def abrir!(colega, modo)
    @call.with_lock do
      raise Voice::CallErrors::CallAlreadyEnded, 'Call already ended' unless @call.in_progress?
      raise Voice::CallErrors::AlreadyAccepted, 'Call is with another agent' unless @call.accepted_by_agent_id == @agent.id
      raise Mudou, 'already passing' if Waha::Ligacoes::Passagem.em_andamento?(@call)
      raise ColegaOcupado, 'colleague busy' unless Waha::Ligacoes::Colegas.new(call: @call, agent: @agent).livre?(colega)

      gravar!(nova(de: @agent, para: [colega.id], modo: modo))
    end
  end

  def nova(de:, para:, modo:, rodada: nil, de_nome: nil)
    { 'id' => SecureRandom.hex(6), 'de' => de&.id, 'de_nome' => de_nome || de&.available_name, 'para' => para,
      'modo' => modo, 'fase' => 'tocando', 'rodada' => rodada, 'desde' => Time.zone.now.to_i }
  end

  # Troca a passagem sob a trava, só nas `fases` dadas; devolve a nova.
  def mudar!(fases:)
    @call.with_lock do
      atual = Waha::Ligacoes::Passagem.de(@call)
      raise Mudou, 'passagem changed' unless @call.in_progress? && atual && fases.include?(atual['fase'])

      gravar!(yield(atual))
    end
  end

  def gravar!(passagem)
    @call.update!(meta: (@call.meta || {}).merge(CHAVE => passagem))
    passagem
  end

  # Tira a passagem `id` (se ainda for ela e não estiver no meio da troca) e a devolve.
  def tirar!(id)
    @call.with_lock do
      atual = Waha::Ligacoes::Passagem.de(@call)
      next nil unless atual && atual['id'] == id && atual['fase'] != 'trocando'

      @call.update!(meta: @call.meta.except(CHAVE))
      atual
    end
  end

  def trocar(passagem)
    espera.trocar!
    confirmar_troca!(passagem)
    avisar([passagem['de']], 'passada', colega: passagem['aceito_nome'])
    Waha::Ligacoes::LinhaDaConversa.atualizar!(@call.inbox, @call.provider_call_id, 'answered',
                                               'agente' => passagem['aceito_nome'], 'passada_por' => passagem['de_nome'])
  rescue Waha::Ligacoes::Espera::SemLado
    # O lado extra caiu antes da troca: nada mudou no motor.
    voltar_da_troca(passagem)
    raise Mudou, 'side left'
  end

  def voltar_da_troca(passagem)
    @call.with_lock do
      next unless Waha::Ligacoes::Passagem.de(@call).to_h['id'] == passagem['id']

      @call.update!(meta: @call.meta.merge(CHAVE => passagem.merge('fase' => 'falando')))
    end
    desfazer('saiu', passagem['id'])
  end

  # A ligação e a conversa passam para o colega.
  def confirmar_troca!(passagem)
    @call.with_lock do
      next if @call.terminal?

      @call.update!(accepted_by_agent_id: passagem['aceito_por'],
                    meta: @call.meta.except(CHAVE, Waha::Ligacoes::Espera::CHAVE).merge('passada_por' => passagem['de_nome']))
      @call.conversation.update!(assignee_id: passagem['aceito_por'])
    end
  end

  def devolver_a_quem_passou(passagem, motivo)
    espera.tirar_da_espera!
    avisar([passagem['de']], 'desfeita', motivo: motivo, colega: passagem['aceito_nome'] || nome_de(passagem['para'].first))
  rescue Voice::CallErrors::CallFailed, Voice::CallErrors::CallAlreadyEnded => e
    Rails.logger.warn("[waha calls] passagem #{@call.id}: o cliente não voltou para quem passou (#{e.class})")
  end

  # Quem passou sumiu: toca de novo para ele, depois para os livres da caixa. Sem ninguém, encerra.
  def resgatar(anterior, rodada)
    para = rodada == 'quem_passou' ? [anterior['de']].compact : Waha::Ligacoes::Colegas.new(call: @call, agent: nil).lista[:livres].pluck(:id)
    return encerrar_sem_ninguem if para.empty?

    passagem = @call.with_lock do
      next nil unless @call.in_progress? && !Waha::Ligacoes::Passagem.em_andamento?(@call)

      gravar!(nova(de: nil, de_nome: anterior['de_nome'], para: para, modo: 'direto', rodada: rodada))
    end
    return if passagem.nil?

    avisar_chegada(passagem)
    agendar(passagem, RODADAS.fetch(rodada))
  end

  def proxima_rodada(passagem, id = nil)
    tirar!(id) if id
    return encerrar_sem_ninguem if passagem['rodada'] == 'livres'

    avisar(destinatarios(passagem), 'desfeita', motivo: 'nao_atendeu') if id
    resgatar(passagem, 'livres')
  end

  def sair_do_resgate(passagem)
    restantes = passagem['para'] - [@agent.id]
    return proxima_rodada(passagem, passagem['id']) if restantes.empty?

    mudar!(fases: %w[tocando]) { |atual| atual.merge('para' => atual['para'] - [@agent.id]) }
  end

  def encerrar_sem_ninguem
    begin
      @motor.encerrar(@call.provider_call_id)
    rescue Waha::Client::Error => e
      Rails.logger.warn("[waha calls] passagem #{@call.id}: encerrar sem ninguém no motor (#{e.class})")
    end
    @call.with_lock do
      next if @call.terminal?

      duracao = @call.started_at && (Time.current - @call.started_at).to_i
      Waha::Ligacoes::Fim.encerrar!(@call, 'completed', end_reason: SEM_NINGUEM, duration_seconds: duracao)
    end
    Waha::Ligacoes::LinhaDaConversa.atualizar!(@call.inbox, @call.provider_call_id, 'ended', 'em_espera' => true,
                                                                                            'duracao' => @call.duration_seconds)
  end

  def destinatarios(passagem)
    [*passagem['para'], passagem['aceito_por']].compact.uniq
  end

  def avisar_chegada(passagem)
    dados = Waha::Ligacoes::Dados.de(@call).merge(
      direction: @call.direction_label, passagem_id: passagem['id'], de_nome: passagem['de_nome'], modo: passagem['modo'],
      resgate: passagem['rodada'].present?, ultima_mensagem: ultima_mensagem
    )
    transmitir(passagem['para'], dados.merge(tipo: 'chegou'))
  end

  def avisar(ids, tipo, **extra)
    transmitir(ids, { id: @call.id, call_id: @call.provider_call_id, provider: 'waha', tipo: tipo, **extra })
  end

  def transmitir(ids, dados)
    User.where(id: Array(ids).compact).pluck(:pubsub_token).compact.each do |token|
      ActionCable.server.broadcast(token, { event: 'voice_call.passagem', data: dados })
    end
  end

  # A última mensagem do cliente, para o colega saber do que se trata antes de atender.
  def ultima_mensagem
    mensagem = @call.conversation.messages.incoming.reorder(id: :desc).first
    return if mensagem.nil?

    anexo = mensagem.attachments.first
    { texto: mensagem.content.to_s.truncate(160), arquivo: anexo && (anexo.file.attached? ? anexo.file.filename.to_s : anexo.file_type) }
  end

  def nome_de(user_id)
    User.find_by(id: user_id)&.available_name
  end

  def agendar(passagem, tempo)
    Waha::Ligacoes::PassagemJob.set(wait: tempo).perform_later(@call.id, passagem['id'], passagem['fase'])
  end

  def espera
    @espera ||= Waha::Ligacoes::Espera.new(call: @call, agent: @agent, motor: @motor)
  end
end
