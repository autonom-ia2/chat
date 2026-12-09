# O que o `call.status` do motor muda na passagem da ligação (#3512), chamado por Waha::Ligacoes::Passagem.do_motor.
module Waha::Ligacoes::AvisoDoMotor
  module_function

  # O `call.status` do motor durante a ligação (Waha::Ligacoes::Status): o lado extra que entrou conta como o
  # "conectou" do navegador do colega (o que chegar primeiro vale); o colega que caiu no falar antes desfaz a passagem; a
  # música própria que faltou no motor é enviada de novo.
  def seguir(call, evento)
    Waha::Ligacoes::Musica.new(call.inbox).reenviar_depois if evento['music'] == 'fallback'
    passagem = Waha::Ligacoes::Passagem.de(call)
    acao = passagem && acao_do_motor(passagem['fase'], evento)
    acao && public_send(acao, call, passagem)
  rescue Waha::Ligacoes::Passagem::Mudou
    nil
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
    Waha::Ligacoes::Passagem.new(call: call, agent: colega).conectou if colega
  end

  def lado_saiu(call, passagem)
    Waha::Ligacoes::Passagem.new(call: call).desfazer('saiu', passagem['id'])
  end

  def principal_voltou(call, passagem)
    Waha::Ligacoes::Passagem.new(call: call).venceu(passagem['id'], 'conferindo')
  end
end
