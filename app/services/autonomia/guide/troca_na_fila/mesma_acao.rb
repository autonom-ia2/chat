# Se duas propostas são a mesma ação, para saber qual cartão dá lugar a qual (`TrocaNaFila`).
module Autonomia::Guide::TrocaNaFila::MesmaAcao
  private

  def pede_algo?(acao) = acao.dig('descricao', 'conserto').present?
  def mesma?(antiga, nova) = qual(antiga).present? && qual(antiga) == qual(nova)
  def a_mesma_na_caixa?(antiga, nova) = mesma?(antiga, nova) && caixa(antiga) == caixa(nova)

  def identidade = ::Autonomia::Guide::CartaoDaCampanha::Identidade

  # O cartão pronto e a proposta mandam a mesma campanha às mesmas pessoas.
  def mesma_campanha?(turno, nova) = (identidade.de(turno.acao)&.mesma?(identidade.de(nova)) && mesmo_publico?(turno.acao, nova)) || false

  # A mesma campanha, para as mesmas pessoas. Na nova, só a que o Guia disse que mudou: "manda também na segunda" deixa as duas. A
  # que já existe na conta é uma só, e a hora nova é dela. A que o Guia só repetiu não mudou nenhuma.
  def a_que_mudou(livres, nova)
    return [] if ja_aberta?(nova)

    da_mesma = prontas_da_mesma(nova)
    return livres & da_mesma.select { |turno| turno.pedido_id == nova[::Autonomia::Guide::TrocaNaFila::TROCA] } if nova_na_conta?(nova)

    da_mesma.one? ? livres & da_mesma : []
  end

  def prontas_da_mesma(nova) = abertas.select { |turno| pronta?(turno) && mesma_campanha?(turno, nova) }
  def nova_na_conta?(nova) = nova.dig('dados', 'caminho', 'id').blank?

  # "Todos menos os VIPs" não tem etiqueta para comparar (`Publico.escolhido`): aí vale só o público escrito igual.
  def mesmo_publico?(uma, outra)
    marcas = [uma, outra].map { |acao| identidade.de(acao).marca }
    marcas.all? { |marca| marca['id'] || marca['publico'] } || campos(uma)['audience'].as_json == campos(outra)['audience'].as_json
  end

  def igual?(uma, outra) = ::Autonomia::Guide::OutrasConversas.o_pedido(uma) == ::Autonomia::Guide::OutrasConversas.o_pedido(outra)

  # Qual ação é, como na tela (`qualAcao`): o registro diz qual é a campanha; a nova, sem ele, é o nome.
  def qual(acao)
    alvo = acao.dig('dados', 'caminho', 'id').presence || campos(acao)['title'].presence
    [acao['nome'], alvo.to_s] if alvo
  end

  def caixa(acao) = campos(acao)['inbox_id'].to_s

  def campos(acao) = ::Autonomia::Guide::OutrasConversas.campos(acao)
end
