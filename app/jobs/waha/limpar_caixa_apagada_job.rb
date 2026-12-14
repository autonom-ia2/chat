# O que ficou no motor de uma caixa apagada com ele fora do ar (#3407 frente D): os conectores dela e, sem outra caixa no número, a
# sessão. Repete até o motor responder. Sem isso, a sessão ficava lá e o número aparecia em uso para quem o cadastrasse de novo.
# A caixa já não existe: o canal é montado só com o que a limpeza confere (a conta, o identificador e os atributos do motor).
class Waha::LimparCaixaApagadaJob < ApplicationJob
  ESPERA = 1.minute
  queue_as :low
  retry_on Waha::Client::Error, wait: :polynomially_longer, attempts: 10

  # A caixa que continua existindo (o apagar voltou atrás) não perde nada. Sob a trava do número: uma caixa nova que pegue o
  # número no meio da limpeza espera, e a limpeza vê que a sessão é dela.
  def perform(account_id, identifier, atributos)
    return if Channel::Api.exists?(identifier: identifier)

    Waha::InboxProvisioner::TravaDoNumero.new(atributos.to_h['session']).segurar do
      Channel::Api.new(account_id: account_id, identifier: identifier, additional_attributes: atributos).limpar_waha!(Waha::Client.new)
    end
  end
end
