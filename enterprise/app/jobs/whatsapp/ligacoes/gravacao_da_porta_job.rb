# Guarda a gravação de uma ligação que espera na porta oficial (#3759, Whatsapp::Ligacoes::GravacaoDaPorta). A falha não
# se repete aqui: enquanto a porta tiver o arquivo, o GravacoesDaPortaJob pede outra vez em até 2 min.
class Whatsapp::Ligacoes::GravacaoDaPortaJob < ApplicationJob
  queue_as :default
  # O id da ligação na Meta traz o número do cliente.
  self.log_arguments = false

  discard_on Waha::Client::Error, Waha::Ligacoes::Gravacao::ShaDiferente, Waha::Ligacoes::Gravacao::ConversaoFalhou do |job, erro|
    Rails.logger.error("[voz] gravação da porta não guardada call=#{job.arguments.first} erro=#{erro.class}")
  end

  def perform(call_id, evento)
    call = Call.whatsapp.find_by(id: call_id)
    Whatsapp::Ligacoes::GravacaoDaPorta.new(call: call, evento: evento).perform if call
  end
end
