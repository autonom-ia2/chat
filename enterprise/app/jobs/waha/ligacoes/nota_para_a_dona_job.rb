# A garantia da nota para a dona da conversa (#3606, C6; Waha::Ligacoes::NotaParaADona): se o resumo ainda não escreveu
# a nota, escreve agora, sem ele. A ligação que ainda segue, ou cujo resumo ainda vem, volta para a fila, no máximo VOLTAS
# vezes (2 h): a ligação presa em curso não vira laço, e a última volta escreve do mesmo jeito.
class Waha::Ligacoes::NotaParaADonaJob < ApplicationJob
  queue_as :low

  VOLTAS = 8

  def perform(call_id, volta = 0)
    call = Call.da_agente_de_voz.find_by(id: call_id)
    return if call.nil?
    return self.class.set(wait: Waha::Ligacoes::NotaParaADona::GARANTIA).perform_later(call.id, volta + 1) if volta < VOLTAS && esperar?(call)

    Waha::Ligacoes::NotaParaADona.escrever(call)
  end

  private

  def esperar?(call)
    call.in_progress? || Waha::Ligacoes::NotaParaADona.resumo_a_caminho?(call)
  end
end
