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
# - Toda passagem acaba: colega não atendeu em 30 s, tocou em "Agora não", ou o áudio dele não conectou em 10 s → o
#   cliente volta para quem passou (`resume`), com uma linha dizendo por quê.
# - Quem passou sumiu (aba fechada, internet caiu) quando a passagem falha: a ligação toca de novo para ele (30 s),
#   depois para todos os livres da caixa, o sugerido primeiro (60 s). Sem ninguém, o painel encerra (regra do Rodrigo).
#   "Sumiu" é o motor sem `audioAttached: true` (o socket principal) por mais de 5 s: na primeira vez, a passagem fica
#   em "conferindo" com o cliente na música e confere de novo (tolerância de reconexão; contrato v1.1).
# O motor é chamado sem a trava (pode levar segundos); a fase "trocando" impede que outro aviso desfaça a troca no meio.
class Waha::Ligacoes::Passagem
  include Waha::Ligacoes::GuardaDaPassagem

  MODOS = %w[direto falar_antes].freeze
  PARA_ATENDER = 30.seconds
  PARA_CONECTAR = 10.seconds
  TOLERANCIA = 5.seconds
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

  # O `call.status` do motor durante a ligação (Waha::Ligacoes::Status): o lado extra que entrou conta como o
  # "conectou" do navegador do colega (o que chegar primeiro vale); o colega que caiu no falar antes desfaz a passagem; a
  # música própria que faltou no motor é enviada de novo.
  def self.do_motor(call, evento)
    Waha::Ligacoes::Musica.new(call.inbox).reenviar_depois if evento['music'] == 'fallback'
    passagem = de(call)
    return if passagem.nil?

    if passagem['fase'] == 'conectando' && evento['sideAttached'] == true
      colega = User.find_by(id: passagem['aceito_por'])
      new(call: call, agent: colega).conectou if colega
    elsif passagem['fase'] == 'falando' && evento['sideAttached'] == false
      new(call: call).desfazer('saiu', passagem['id'])
    elsif passagem['fase'] == 'conferindo' && evento['audioAttached'] == true
      new(call: call).venceu(passagem['id'], 'conferindo')
    end
  rescue Mudou
    nil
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
    raise Mudou, 'no passagem' unless passagem && passagem['fase'] != 'conferindo' &&
                                      (passagem['para'].include?(@agent.id) || passagem['aceito_por'] == @agent.id)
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
    return conferir_quem_passou(id) if fase == 'conferindo'
    return resgate.proxima(passagem, id) if passagem['rodada'].present?

    desfazer(fase == 'tocando' ? 'nao_atendeu' : 'saiu', id)
  end

  # A passagem acabou sem a troca: quem recebia vê que voltou; o cliente volta para quem passou, se ele ainda estiver.
  def desfazer(motivo, id)
    passagem = tirar!(id)
    return if passagem.nil?

    avisar(destinatarios(passagem), 'desfeita', motivo: motivo)
    return resgate.proxima(passagem) if passagem['rodada'].present?
    return devolver_a_quem_passou(passagem, motivo) if espera.principal_no_audio?

    # Quem passou não está no áudio: confere de novo daqui a 5 s, com o cliente na música e ninguém vendo tocar (o
    # colega já recebeu o "desfeita" e não conta mais como ocupado).
    conferindo = @call.with_lock do
      next unless @call.in_progress? && !Waha::Ligacoes::Passagem.em_andamento?(@call)

      gravar!(passagem.merge('fase' => 'conferindo', 'aceito_por' => nil, 'motivo' => motivo))
    end
    agendar(conferindo, TOLERANCIA) if conferindo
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

  def trocar(passagem)
    espera.trocar!
    confirmar_troca!(passagem)
    # Quem passou vê com quem ficou; quem recebeu passa a estar com a ligação (no falar antes, sai da conversa a dois).
    avisar([passagem['de'], passagem['aceito_por']], 'passada', colega: passagem['aceito_nome'])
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

  def conferir_quem_passou(id)
    passagem = tirar!(id)
    return if passagem.nil?
    return devolver_a_quem_passou(passagem, passagem['motivo']) if espera.principal_no_audio?

    resgate.comecar(passagem)
  end

  def sair_do_resgate(passagem)
    restantes = passagem['para'] - [@agent.id]
    return resgate.proxima(passagem, passagem['id']) if restantes.empty?

    mudar!(fases: %w[tocando]) { |atual| atual.merge('para' => atual['para'] - [@agent.id]) }
  end

  def avisar(ids, tipo, **extra)
    aviso.para(ids, tipo, **extra)
  end

  def resgate
    @resgate ||= Waha::Ligacoes::Resgate.new(call: @call, motor: @motor)
  end

  def nome_de(user_id)
    User.find_by(id: user_id)&.available_name
  end

  def espera
    @espera ||= Waha::Ligacoes::Espera.new(call: @call, agent: @agent, motor: @motor)
  end
end
