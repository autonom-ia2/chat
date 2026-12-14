# Passar a ligação da caixa WAHA para um colega (#3512, motor com `callsFeatures: ["hold"]`). Contrato: comentário da #3512, seções 5,
# 7 e 9. O motor só põe em espera, recebe o colega como lado extra e troca os lados; o resto mora aqui, em
# `call.meta['passagem']`, sob a trava da linha do `Call`:
#   id, de (quem passou), de_nome, para (ids que veem o cartão tocar), modo (direto | falar_antes),
#   fase (tocando → conectando → falando → trocando; ou conferindo), aceito_por, aceito_nome, rodada (nil | quem_passou |
#   livres)
#
# - Passar: o cliente vai para a música e o cartão toca só para o colega (voice_call.passagem, tipo "chegou").
# - Atender: o colega recebe o endereço do áudio como lado extra; conectou, no direto a troca sai na hora, e no falar
#   antes quem passou decide ("Passar a ligação para Bruno").
# - Toda passagem acaba: colega não atendeu em 30 s, tocou em "Agora não", o áudio dele não conectou em 10 s, ou a
#   troca falhou no motor (duas tentativas; vigia de 30 s na fase "trocando") → o cliente volta para quem passou
#   (`resume`), com uma linha dizendo por quê.
# - Quem passou sumiu (aba fechada, internet caiu) quando a passagem falha: a ligação toca de novo para ele (30 s),
#   depois para todos os livres da caixa, o sugerido primeiro (60 s). Sem ninguém, o painel encerra (regra do Rodrigo).
#   "Sumiu" é o motor sem `audioAttached: true` (o socket principal) por mais de 5 s (Waha::Ligacoes::Resgate).
# - Só recebe a passagem quem a lista de colegas mostraria: membro da caixa, sem o funil escondendo a conversa.
# O motor é chamado sem a trava (pode levar segundos); a fase "trocando" impede que outro aviso desfaça a troca no meio.
class Waha::Ligacoes::Passagem
  include Waha::Ligacoes::GuardaDaPassagem

  MODOS = %w[direto falar_antes].freeze
  PARA_ATENDER = 30.seconds
  PARA_CONECTAR = 10.seconds
  # Duas tentativas de troca (6 s cada) cabem com folga; passou disso, a troca falhou.
  PARA_TROCAR = 30.seconds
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

  # O `call.status` do motor durante a ligação (Waha::Ligacoes::Status): ver Waha::Ligacoes::AvisoDoMotor.
  def self.do_motor(call, evento)
    Waha::Ligacoes::AvisoDoMotor.seguir(call, evento)
  end

  # A ligação acabou (o cliente desligou) com uma passagem em andamento: quem a recebia vê que ela não aconteceu.
  def self.acabou(call, passagem)
    return if passagem.nil?

    Waha::Ligacoes::AvisoDaPassagem.new(call).para([*passagem['para'], passagem['aceito_por']].compact.uniq, 'desfeita',
                                                   motivo: 'cliente_desligou')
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
    aviso.chegou(passagem)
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
    # Como no atender (#3502): a outra ligação deste atendente acaba antes de o áudio dele abrir aqui.
    Waha::Ligacoes::Atendimento.new(call: @call, agent: @agent, motor: @motor).encerrar_a_outra_do_atendente
    espera.endereco_do_lado
  end

  # O áudio do colega conectou. No direto (e no resgate), a ligação passa já; no falar antes, os dois conversam.
  # O navegador avisa quando o socket abre, mas o lado extra só existe no motor quando ele diz `sideAttached` (o aviso
  # dele chama este passo já `confirmado`). Sem o lado no motor, nada muda aqui: a troca sairia antes e o motor
  # responderia no_side. O aviso do motor decide, ou o vigia dos 10 s, que confere o motor antes de desfazer.
  # `id`: só a passagem em que o pedido foi feito (Waha::Ligacoes::PedidoDaPassagemJob), conferida sob a trava; vale
  # também para concluir, recusar e cancelar.
  def conectou(confirmado: false, id: nil)
    return unless confirmado || espera.lado_no_motor?(**Waha::Client::LIMITE_DA_TELA)

    atual = mudar!(fases: %w[conectando], id: id) do |passagem|
      raise Mudou, 'not for this agent' unless passagem['aceito_por'] == @agent.id

      passagem.merge('fase' => passagem['modo'] == 'direto' ? 'trocando' : 'falando')
    end
    return trocar(atual) if atual['fase'] == 'trocando'

    avisar([atual['de']], 'falando', colega: atual['aceito_nome'])
  end

  # Falar antes: quem passou toca em "Passar a ligação para Bruno".
  def concluir(id: nil)
    atual = mudar!(fases: %w[falando], id: id) do |passagem|
      raise Mudou, 'not the one who passed' unless passagem['de'] == @agent.id

      passagem.merge('fase' => 'trocando')
    end
    trocar(atual)
  end

  # O colega tocou em "Agora não" (ou o áudio dele não abriu). No resgate, só sai da lista de quem vê tocar.
  def recusar(id: nil)
    passagem = Waha::Ligacoes::Passagem.de(@call)
    raise Mudou, 'no passagem' unless recebe?(passagem) && (id.nil? || passagem['id'] == id)
    return sair_do_resgate(passagem) if passagem['rodada'].present? && passagem['fase'] == 'tocando'

    desfazer(passagem['fase'] == 'tocando' ? 'nao_pode' : 'saiu', passagem['id'])
  end

  # Quem passou desistiu ("Voltar para o cliente").
  def cancelar(id: nil)
    passagem = Waha::Ligacoes::Passagem.de(@call)
    raise Mudou, 'no passagem' if passagem.nil? || passagem['fase'] == 'trocando' || (id && passagem['id'] != id)
    raise Mudou, 'not the one who passed' unless @call.accepted_by_agent_id == @agent.id

    desfazer('cancelou', passagem['id'])
  end

  # O tempo de uma fase acabou (PassagemJob). Só age se a passagem ainda for a mesma e estiver na mesma fase.
  def venceu(id, fase)
    passagem = Waha::Ligacoes::Passagem.de(@call)
    return unless @call.in_progress? && passagem.to_h.values_at('id', 'fase') == [id, fase]
    return resgate.conferir(id) if fase == 'conferindo'
    return desfazer('falhou', id, trocando: true) if fase == 'trocando'
    return Waha::Ligacoes::AvisoDoMotor.lado_entrou(@call, passagem) if fase == 'conectando' && espera.lado_no_motor?

    vencer_o_toque(passagem, id, fase)
  end

  # A passagem acabou sem a troca: quem recebia vê que voltou; o cliente volta para quem passou (Resgate#devolver). No
  # resgate, a rodada toca de novo para os outros pelo tempo que falta.
  def desfazer(motivo, id, trocando: false)
    passagem = tirar!(id, trocando: trocando)
    return if passagem.nil?

    avisar(destinatarios(passagem), 'desfeita', motivo: motivo)
    # Quem passou cancelou: ele está aqui, mesmo no meio de uma rodada.
    return resgate.continuar(passagem) if passagem['rodada'].present? && motivo != 'cancelou'

    resgate.devolver(passagem, motivo)
  end

  private

  def vencer_o_toque(passagem, id, fase)
    return resgate.proxima(passagem, id) if passagem['rodada'].present? && fase == 'tocando'

    desfazer(fase == 'tocando' ? 'nao_atendeu' : 'saiu', id)
  end

  # Quem pede está recebendo esta passagem (e ela não está sendo conferida).
  def recebe?(passagem)
    return false if passagem.nil? || passagem['fase'] == 'conferindo'

    passagem['para'].include?(@agent.id) || passagem['aceito_por'] == @agent.id
  end

  def abrir!(colega, modo)
    @call.with_lock do
      raise Voice::CallErrors::CallAlreadyEnded, 'Call already ended' unless @call.in_progress?
      raise Voice::CallErrors::AlreadyAccepted, 'Call is with another agent' unless @call.accepted_by_agent_id == @agent.id
      raise Mudou, 'already passing' if Waha::Ligacoes::Passagem.em_andamento?(@call)

      colegas = Waha::Ligacoes::Colegas.new(call: @call, agent: @agent)
      raise ActiveRecord::RecordNotFound, 'not a colleague of this inbox' unless colegas.candidato?(colega)
      raise ColegaOcupado, 'colleague busy' unless colegas.livre?(colega)

      gravar!(nova(de_quem: @agent, para: [colega.id], modo: modo))
    end
  end

  def trocar(passagem)
    agendar(passagem, PARA_TROCAR)
    trocar_no_motor!
    confirmar_troca!(passagem)
    # Quem passou vê com quem ficou; quem recebeu passa a estar com a ligação (no falar antes, sai da conversa a dois).
    avisar([passagem['de'], passagem['aceito_por']], 'passada', colega: passagem['aceito_nome'])
    Waha::Ligacoes::LinhaDaConversa.atualizar!(@call.inbox, @call.provider_call_id, 'answered',
                                               'agente' => passagem['aceito_nome'], 'passada_por' => passagem['de_nome'])
  rescue Waha::Ligacoes::Espera::SemLado
    # O lado extra caiu antes da troca: nada mudou no motor.
    voltar_da_troca(passagem)
    raise Mudou, 'side left'
  rescue Voice::CallErrors::CallAlreadyEnded
    # O cliente desligou: o fim que o motor avisa encerra a ligação e a passagem (Passagem.acabou).
    raise Mudou, 'call ended'
  rescue Voice::CallErrors::CallFailed
    # O motor falhou nas duas tentativas (5xx, tempo): a ligação volta para quem passou, ou segue o resgate.
    desfazer('falhou', passagem['id'], trocando: true)
    raise Mudou, 'handover failed'
  end

  def trocar_no_motor!
    espera.trocar!
  rescue Waha::Ligacoes::Espera::SemLado
    raise
  rescue Voice::CallErrors::CallFailed
    espera.trocar!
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

  # Sai da lista sob a trava (a passagem ainda tocando, a mesma do pedido); o último a sair passa para a próxima rodada.
  # Ler e decidir fora da trava deixava a recusa atrasada derrubar a ligação que outro já tinha atendido (#3599).
  def sair_do_resgate(passagem)
    atual = mudar!(fases: %w[tocando], id: passagem['id']) { |agora| agora.merge('para' => agora['para'] - [@agent.id]) }
    resgate.proxima(atual, atual['id']) if atual['para'].empty?
  end

  def avisar(ids, tipo, **extra)
    aviso.para(ids, tipo, **extra)
  end

  def resgate
    @resgate ||= Waha::Ligacoes::Resgate.new(call: @call, motor: @motor)
  end

  def espera
    @espera ||= Waha::Ligacoes::Espera.new(call: @call, agent: @agent, motor: @motor)
  end
end
