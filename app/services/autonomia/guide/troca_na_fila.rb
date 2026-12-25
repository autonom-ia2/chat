# A pessoa respondeu ao conserto do cartão escrevendo ou falando, e o Guia propôs a mesma ação de novo, em outra pergunta
# (#4212). A corrigida toma o lugar da antiga e leva as que esperavam atrás dela. Sem isto a antiga, sem resposta, segurava
# a fila (`FilaDeAcoes`), e o resto do pedido nunca aparecia.
#
# Só troca a que pedia conserto e tinha outra atrás. A tela sabe quais saíram por `no_lugar_de`: a pessoa não disse "Não".
# A que esperava e deu lugar a outro turno fica fora da tela (`CHAVE`): a pessoa nunca a viu.
class Autonomia::Guide::TrocaNaFila
  CHAVE = 'trocada'.freeze

  # `turno`: o da pergunta de agora, travado. `acao`: a proposta dele, com as próximas.
  def initialize(turno, acao)
    @turno = turno
    @acao = acao
  end

  # -> o `acao` que vale: o mesmo, ou com as que esperavam na fila antiga. Se a corrigida ainda pede algo, elas vêm antes.
  def perform
    return @acao if @acao.blank?

    antigas = trocadas
    return @acao if antigas.empty?

    repetidas, esperam = atras_de(antigas).partition { |acao| proposta_de_novo?(acao) }
    acao = ::Autonomia::Guide::FilaDeAcoes.montar([*novas, *esperam.map(&:with_indifferent_access)])
    # A primeira mora no turno da pergunta: se ela esperava, o turno que era dela sai.
    tirar(antigas, [*repetidas.pluck('pedido_id'), acao['pedido_id']])
    acao.except('pedido_id').merge('no_lugar_de' => antigas.map(&:pedido_id))
  end

  # As frases das que vão entrar na fila desta proposta, para o Guia falar do que a tela vai mostrar. Só lê. A que também
  # pede algo fica de fora: ela não passa na frente da corrigida.
  def esperam
    return [] if @acao.blank?

    prontas = atras_de(a_trocar).reject { |acao| proposta_de_novo?(acao) || acao.dig('descricao', 'conserto') }
    prontas.map { |acao| acao.dig('descricao', 'frase') }
  end

  private

  def a_trocar = anteriores.select { |turno| turno.acao_estado.nil? && corrigida?(turno.acao) && fila.proximas(turno).any? }
  def trocadas = a_trocar.select { |turno| turno.lock!.acao_estado.nil? }
  def atras_de(antigas) = antigas.flat_map { |antiga| fila.proximas(antiga) }

  def tirar(antigas, escondidas)
    antigas.each { |antiga| antiga.update!(acao_estado: ::Autonomia::Guide::Turno::ACAO_CANCELADA) }
    anteriores.select { |turno| escondidas.include?(turno.pedido_id) }.each do |turno|
      turno.update!(acao_estado: ::Autonomia::Guide::Turno::ACAO_CANCELADA, diagnostico: turno.diagnostico.to_h.merge(CHAVE => true))
    end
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
end
