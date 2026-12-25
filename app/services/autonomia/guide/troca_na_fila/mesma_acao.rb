# Se duas propostas são a mesma ação, para saber qual cartão dá lugar a qual (`TrocaNaFila`).
module Autonomia::Guide::TrocaNaFila::MesmaAcao
  private

  def pede_algo?(acao) = acao.dig('descricao', 'conserto').present?
  def mesma?(antiga, nova) = qual(antiga).present? && qual(antiga) == qual(nova)
  def a_mesma_na_caixa?(antiga, nova) = mesma?(antiga, nova) && caixa(antiga) == caixa(nova)

  def identidade = ::Autonomia::Guide::CartaoDaCampanha::Identidade

  def mesma_campanha?(turno, nova) = identidade.de(turno.acao)&.mesma?(identidade.de(nova))
  def igual?(uma, outra) = ::Autonomia::Guide::OutrasConversas.o_pedido(uma) == ::Autonomia::Guide::OutrasConversas.o_pedido(outra)

  # Qual ação é, como na tela (`qualAcao`): o registro diz qual é a campanha; a nova, sem ele, é o nome.
  def qual(acao)
    alvo = acao.dig('dados', 'caminho', 'id').presence || campos(acao)['title'].presence
    [acao['nome'], alvo.to_s] if alvo
  end

  def caixa(acao) = campos(acao)['inbox_id'].to_s

  def campos(acao) = ::Autonomia::Guide::OutrasConversas.campos(acao)
end
