# A pessoa respondeu ao conserto do cartão escrevendo ou falando, e o Guia propôs a mesma ação de novo, em outra pergunta
# (#4212). A corrigida toma o lugar da antiga e leva as que esperavam atrás dela. Sem isto a antiga, sem resposta, segurava
# a fila (`FilaDeAcoes`), e o resto do pedido nunca aparecia.
#
# Só troca a que pedia conserto e tinha outra atrás. A tela sabe quais saíram por `no_lugar_de`: a pessoa não disse "Não".
class Autonomia::Guide::TrocaNaFila
  # `turno`: o da pergunta de agora, travado. `acao`: a proposta dele, com as próximas.
  def initialize(turno, acao)
    @turno = turno
    @acao = acao
  end

  # -> o `acao` que vale: o mesmo, ou com as que esperavam na fila antiga depois das dele.
  def perform
    return @acao if @acao.blank?

    antigas = trocadas
    return @acao if antigas.empty?

    repetidas, esperam = antigas.flat_map { |antiga| fila.proximas(antiga) }.partition { |acao| proposta_de_novo?(acao) }
    tirar(antigas, repetidas.pluck('pedido_id'))
    com_as_que(esperam).merge('no_lugar_de' => antigas.map(&:pedido_id))
  end

  private

  def trocadas
    anteriores.select { |turno| turno.acao_estado.nil? && corrigida?(turno.acao) && fila.proximas(turno).any? }
              .select { |turno| turno.lock!.acao_estado.nil? }
  end

  # A que esperava e o Guia também propôs de novo a pessoa nunca viu: vale a nova.
  def tirar(antigas, repetidas)
    antigas.each { |antiga| antiga.update!(acao_estado: ::Autonomia::Guide::Turno::ACAO_CANCELADA) }
    anteriores.select { |turno| repetidas.include?(turno.pedido_id) }.each(&:destroy!)
  end

  # O que saiu com um acesso que a pessoa perdeu não volta para a tela dela.
  def anteriores
    @anteriores ||= begin
      acesso = ::Autonomia::Guide::AcessoDoTurno.de(@turno.conversa.account, @turno.conversa.user)
      @turno.conversa.turnos.where.not(acao: nil).where.not(id: @turno.id).reject { |turno| acesso.esconde?(turno) }
    end
  end

  def fila = (@fila ||= ::Autonomia::Guide::FilaDeAcoes.new(anteriores))
  def novas = [@acao, *Array(@acao.dig('fila', 'proximas'))]

  # Faltava algo nela, e ela voltou.
  def corrigida?(acao)
    acao.dig('descricao', 'conserto').present? && qual(acao).present? && novas.any? { |nova| qual(nova) == qual(acao) }
  end

  def proposta_de_novo?(acao)
    corrigida?(acao) || novas.any? { |nova| nova.slice('nome', 'dados').as_json == acao.slice('nome', 'dados').as_json }
  end

  # Qual ação é, como na tela (`qualAcao`): o registro diz qual é a campanha; a nova, sem ele, é o nome.
  def qual(acao)
    corpo = acao.dig('dados', 'corpo').to_h
    corpo = corpo['campaign'] if corpo['campaign'].is_a?(Hash)
    alvo = acao.dig('dados', 'caminho', 'id').presence || corpo['title'].presence
    [acao['nome'], alvo.to_s] if alvo
  end

  def com_as_que(esperam)
    return @acao if esperam.empty?

    todas = [*novas, *esperam]
    primeira, *proximas = todas.map.with_index(1) { |acao, posicao| acao.merge('fila' => { 'posicao' => posicao, 'total' => todas.size }) }
    primeira.merge('fila' => primeira['fila'].merge('proximas' => proximas))
  end
end
