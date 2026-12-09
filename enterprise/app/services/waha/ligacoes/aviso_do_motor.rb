# O que o `call.status` do motor muda na passagem da ligação (#3512), chamado por Waha::Ligacoes::Passagem.do_motor.
module Waha::Ligacoes::AvisoDoMotor
  module_function

  # O `call.status` do motor durante a ligação (Waha::Ligacoes::Status): o lado extra que entrou é o "conectou" do
  # colega; o colega que caiu no falar antes desfaz a passagem; a música própria que faltou no motor é enviada de novo.
  # Sem passagem, a espera do cartão segue a do motor.
  #
  # Os avisos podem chegar fora de ordem (o StatusJob roda em paralelo): um aviso só muda alguma coisa se o motor,
  # consultado agora, pede a mesma mudança. Motor sem resposta: nada muda (os tempos da passagem cobrem).
  def seguir(call, evento)
    Waha::Ligacoes::Musica.new(call.inbox).reenviar_depois if evento['music'] == 'fallback'
    passagem = Waha::Ligacoes::Passagem.de(call)
    return acertar_espera(call, evento) if passagem.nil?

    acao = acao_do_motor(passagem['fase'], evento)
    acao && acao_do_motor(passagem['fase'], agora(call)) == acao && public_send(acao, call, passagem)
  rescue Waha::Ligacoes::Passagem::Mudou, Voice::CallErrors::CallAlreadyEnded
    nil
  end

  # A resposta do hold (ou do resume) se perdeu com o motor tendo feito: o cartão diz uma coisa e o motor outra.
  def acertar_espera(call, evento)
    return unless evento.key?('onHold') && evento['onHold'] != call.meta.to_h.key?(Waha::Ligacoes::Espera::CHAVE)

    no_motor = agora(call)
    Waha::Ligacoes::Espera.new(call: call).acertar!(no_motor) if no_motor['onHold'] == evento['onHold']
  end

  def agora(call)
    Waha::Ligacoes::Espera.new(call: call).agora_no_motor
  end

  # O que o aviso do motor muda na fase em que a passagem está (nil: nada).
  def acao_do_motor(fase, evento)
    case fase
    when 'conectando' then :lado_entrou if evento['sideAttached'] == true
    when 'falando' then :lado_saiu if evento['sideAttached'] == false
    when 'conferindo' then :principal_voltou if evento['audioAttached'] == true
    end
  end

  def lado_entrou(call, passagem)
    colega = User.find_by(id: passagem['aceito_por'])
    Waha::Ligacoes::Passagem.new(call: call, agent: colega).conectou(confirmado: true) if colega
  end

  def lado_saiu(call, passagem)
    Waha::Ligacoes::Passagem.new(call: call).desfazer('saiu', passagem['id'])
  end

  def principal_voltou(call, passagem)
    Waha::Ligacoes::Passagem.new(call: call).venceu(passagem['id'], 'conferindo')
  end
end
