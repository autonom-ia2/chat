# Guarda a gravação de uma ligação que espera na porta oficial (#3759, Whatsapp::Ligacoes::GravacaoDaPorta). A falha
# passageira tenta de novo aqui; depois disso, o GravacoesDaPortaJob pede outra vez enquanto a porta tiver o arquivo.
class Whatsapp::Ligacoes::GravacaoDaPortaJob < ApplicationJob
  queue_as :default

  retry_on Waha::Client::Error, Waha::Ligacoes::Gravacao::ShaDiferente, Waha::Ligacoes::Gravacao::ConversaoFalhou,
           wait: :polynomially_longer, attempts: 3 do |job, erro|
    Rails.logger.error("[voz] gravação da porta não guardada call=#{job.arguments.first} erro=#{erro.class}")
  end

  def perform(call_id, evento)
    call = Call.whatsapp.find_by(id: call_id)
    Whatsapp::Ligacoes::GravacaoDaPorta.new(call: call, evento: evento).perform if call
  end
end
