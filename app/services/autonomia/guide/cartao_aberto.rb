# A pessoa ainda não respondeu ao cartão de uma campanha, e o Guia propõe a mesma com outra hora ou outro texto (#4085). "Muda
# para segunda" troca o cartão; "manda também na segunda" é mais um envio. Quem sabe é o modelo, que leu o pedido: a ferramenta
# pergunta a ele antes de mexer no cartão que a pessoa está vendo. Sem resposta dele, ficam os dois.
class Autonomia::Guide::CartaoAberto
  # O que o modelo põe no `caminho_json` quando é mudança: o número do cartão que sai.
  NO_LUGAR_DE = :no_lugar_de

  def initialize(turno_id)
    @turno_id = turno_id
    # O pedido de cada cartão de que o modelo já sabe, com o número que ele recebeu.
    @perguntados = {}
    @sem_resposta = []
  end

  # -> [{ id:, frase: }] dos cartões de que o modelo ainda não disse, ou vazio. Uma vez por cartão em cada turno, a não ser que o
  # número que ele deu não exista.
  def perguntar(nova, no_lugar_de)
    abertos = da_mesma(nova)
    return [] if escolhido(abertos, no_lugar_de)

    faltam = no_lugar_de.present? ? abertos : abertos.reject { |turno| @perguntados.key?(turno.pedido_id) }
    @perguntados.merge!(faltam.to_h { |turno| [turno.pedido_id, turno.id] })
    faltam.map { |turno| { id: turno.id, frase: ::Autonomia::Guide::Memorias::Linha.new(turno.conversa.account).frase_da_acao(turno) } }
  end

  # O modelo pode terminar sem dizer: a nova entra assim mesmo, ao lado da antiga. Se a pessoa confirmou a antiga no meio, a nova
  # chega parada, porque ninguém disse que são duas.
  def esperar(nova) = @sem_resposta << nova
  def esquecer(nova) = @sem_resposta.reject! { |outra| a_mesma_hora?(outra, nova) }

  # -> as que ficaram sem resposta, uma vez só.
  def sem_resposta = @sem_resposta.shift(@sem_resposta.size)

  # O que ele decidiu, para a fila: a que sai, e os pedidos das que ficam ao lado da nova. A que ele mudou não fica ao lado nem se
  # a pessoa a confirmou no meio: aí a nova chega parada (`TrocaNaFila#saiu`), e não sai uma segunda.
  def decisao(nova, no_lugar_de)
    esquecer(nova)
    ficam = @perguntados.reject { |_, numero| numero.to_s == no_lugar_de.to_s }.keys
    { ::Autonomia::Guide::TrocaNaFila::TROCA => escolhido(da_mesma(nova), no_lugar_de)&.pedido_id,
      ::Autonomia::Guide::OutrasConversas::AS_DUAS => ficam }
  end

  private

  def escolhido(abertos, numero) = abertos.find { |turno| turno.id.to_s == numero.to_s }

  def da_mesma(nova)
    turno = ::Autonomia::Guide::Turno.find_by(id: @turno_id) if @turno_id
    turno ? ::Autonomia::Guide::TrocaNaFila.new(turno, nova.with_indifferent_access).a_escolher : []
  end

  def a_mesma_hora?(uma, outra)
    marcas = [uma, outra].map { |acao| ::Autonomia::Guide::CartaoDaCampanha::Identidade.de(acao.with_indifferent_access) }
    marcas.all? && marcas.first.mesma?(marcas.last) && marcas.first.marca['hora'] == marcas.last.marca['hora']
  end
end
