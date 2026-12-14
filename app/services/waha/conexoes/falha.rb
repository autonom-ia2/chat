# O código que a tela recebe quando o pedido ao motor falhou (#3407 E11 e E15). Cada causa tem o seu texto: o motor fora é problema
# do nosso lado e a tela tenta sozinha; a caixa já sendo refeita por outro toque é só esperar; o resto, tentar de novo.
module Waha::Conexoes::Falha
  SEM_RESPOSTA = Waha::InboxProvisioner::NO_ANSWER_STATUSES

  module_function

  # Resposta ilegível (InvalidResponse) não é motor fora: ele respondeu.
  def motor_fora?(erro)
    erro.is_a?(Waha::Client::Error) && !erro.is_a?(Waha::Client::InvalidResponse) && (erro.status.nil? || SEM_RESPOSTA.include?(erro.status))
  end

  def codigo(erro, padrao)
    return Waha::Conexoes::SessaoPerdida::OCUPADA if Waha::Conexoes::SessaoPerdida.ocupada?(erro)

    motor_fora?(erro) ? 'engine_unavailable' : padrao
  end
end
