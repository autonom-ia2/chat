# Os gatilhos da ligação (#3637, item 2): "Ligação recebida", "Ligação perdida" e "Ligação encerrada com resumo". Quem
# chama é o AutomacaoListener, com os eventos de domínio da ligação (Call::Eventos, no overlay), que já saem uma vez
# por ligação e por tipo. Rodam na conversa da ligação.
#
# A marca do evento é o tipo com a ligação ("ligacao.perdida:<id>"): o evento repetido não abre outra execução, e cada
# ligação abre a sua. As três são de conversa e valem com o motor, como "mensagem que falhou"; o editor só as oferece
# com as ligações pelo painel ligadas na conta (`requer` no catálogo, CatalogoDoEsquema), porque sem elas nenhuma
# ligação chega ao painel e o gatilho nunca dispara.
module Autonomia::Automacao::Ligacao
  # O tipo do gatilho é o nome do evento.
  RECEBIDA = Events::Types::LIGACAO_RECEBIDA
  PERDIDA = Events::Types::LIGACAO_PERDIDA
  COM_RESUMO = Events::Types::LIGACAO_ENCERRADA_COM_RESUMO
  TIPOS = [RECEBIDA, PERDIDA, COM_RESUMO].freeze
  # A flag das ligações pelo painel (Waha::Ligacoes::Chave::FLAG, no overlay).
  FLAG = 'ligacoes_no_painel'.freeze
  GRUPO = 'ligacao'.freeze

  module_function

  def da_ligacao?(tipo) = TIPOS.include?(tipo.to_s)

  def comecar(call, tipo)
    return if call.nil?

    ::Autonomia::Automacao::Escuta.comecar(call.conversation, tipo, evento: "#{tipo}:#{call.id}")
  end
end
