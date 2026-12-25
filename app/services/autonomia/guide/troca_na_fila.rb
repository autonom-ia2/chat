# A pessoa respondeu ao conserto do cartão escrevendo ou falando, e o Guia propôs a mesma ação de novo, em outra pergunta
# (#4212). A corrigida toma o lugar da antiga e leva as que esperavam atrás dela. Sem isto a antiga, sem resposta, segurava
# a fila (`FilaDeAcoes`), e o resto do pedido nunca aparecia.
#
# Só troca a que estava à vista e pedia conserto. A tela sabe quais saíram por `no_lugar_de`: a pessoa não disse "Não".
#
# O toque pode vir no mesmo instante, ou depois, de uma aba que ainda mostra a antiga. Os turnos ficam travados até a
# proposta ser gravada, e quem sai aponta para quem ficou (`CORRIGIDA`, `CHAVE`): o toque atrasado não executa a hora velha
# (`AcaoConfirmada`). Se o toque veio antes, a corrigida chega parada (`JA_FOI`).
class Autonomia::Guide::TrocaNaFila
  # A que esperava e deu lugar a outro turno com a mesma ação: fica fora da tela, a pessoa nunca a viu. O valor é o pedido dele.
  CHAVE = 'trocada'.freeze
  # A antiga que deu lugar à corrigida: o pedido da pergunta que a trouxe.
  CORRIGIDA = 'corrigida_em'.freeze
  # No `acao` da corrigida, para a tela dizer por que ela não pergunta: a antiga foi confirmada enquanto o Guia preparava esta.
  JA_FOI = 'ja_foi'.freeze

  # `turno`: o da pergunta de agora, travado. `acao`: a proposta dele, com as próximas.
  def initialize(turno, acao)
    @turno = turno
    @acao = acao
  end

  # -> o `acao` que vale: o mesmo, ou com as que esperavam na fila antiga. Se a corrigida ainda pede algo, elas vêm antes.
  def perform
    return @acao if @acao.blank?

    travar
    saiu = novas.select { |nova| ja_foi?(nova) }
    antigas = a_trocar(novas - saiu)
    saiu.empty? && antigas.empty? ? @acao : trocar(antigas, saiu)
  end

  # As frases das que vão entrar na fila desta proposta, para o Guia falar do que a tela vai mostrar. Só lê. A que também
  # pede algo fica de fora: ela não passa na frente da corrigida.
  def esperam
    return [] if @acao.blank?

    prontas = atras_de(a_trocar(novas)).reject { |acao| proposta_de_novo?(acao) || acao.dig('descricao', 'conserto') }
    prontas.map { |acao| acao.dig('descricao', 'frase') }
  end

  private

  def trocar(antigas, saiu)
    repetidas, esperam = atras_de(antigas).partition { |acao| proposta_de_novo?(acao) }
    acao = montar(saiu, esperam)
    tirar(antigas, repetidas, acao)
    acao = acao.except('pedido_id')
    antigas.empty? ? acao : acao.merge('no_lugar_de' => antigas.map(&:pedido_id))
  end

  # Sempre na mesma ordem, e já relidos: o toque que chegou primeiro aparece aqui, e o que chegou depois espera.
  def travar = anteriores.select(&:acao_aberta?).sort_by(&:id).each(&:lock!)

  # As que pediam conserto e voltaram, uma por proposta: de duas com o mesmo nome, a da mesma caixa, ou a última que ela viu.
  def a_trocar(propostas)
    abertos = a_vista_pedindo_algo
    propostas.filter_map do |nova|
      abertos.select { |turno| mesma?(turno.acao, nova) }.max_by { |turno| [caixa(turno.acao) == caixa(nova) ? 1 : 0, turno.id] }
    end.uniq
  end

  def a_vista_pedindo_algo
    anteriores.select { |turno| turno.acao_estado.nil? && pede_algo?(turno.acao) && !fila.espera_a_vez?(turno) }
  end

  def atras_de(antigas) = antigas.flat_map { |antiga| fila.proximas(antiga) }

  # A que já foi fica por último: ela não pergunta, e na frente seguraria as outras.
  def montar(saiu, esperam)
    ::Autonomia::Guide::FilaDeAcoes.montar([*(novas - saiu), *esperam.map(&:with_indifferent_access)],
                                           saiu.map { |nova| nova.merge(JA_FOI => true) })
  end

  # A primeira mora no turno da pergunta: se ela esperava, o turno que era dela sai, como o da que voltou nesta proposta.
  def tirar(antigas, repetidas, acao)
    antigas.each { |antiga| sair(antiga, CORRIGIDA => @turno.pedido_id) }
    sair(turno_de(acao), CHAVE => @turno.pedido_id) if acao['pedido_id'] && turno_de(acao)
    repetidas.each { |repetida| sair(turno_de(repetida), destino_da(repetida, acao)) }
  end

  def sair(turno, destino)
    turno.update!(acao_estado: ::Autonomia::Guide::Turno::ACAO_CANCELADA, diagnostico: turno.diagnostico.to_h.merge(destino))
  end

  # A que voltou completa não é o mesmo pedido: o toque na antiga leva à nova, sem executar.
  def destino_da(repetida, acao)
    ficou = [acao, *Array(acao.dig('fila', 'proximas'))].find { |nova| volta?(nova, repetida) }
    pedido = (ficou.equal?(acao) ? nil : ficou['pedido_id']) || @turno.pedido_id
    { CHAVE => pedido, CORRIGIDA => (pedido unless igual?(ficou, repetida)) }.compact
  end

  def turno_de(acao) = anteriores.find { |turno| turno.pedido_id == acao['pedido_id'] }

  # O que saiu com um acesso que a pessoa perdeu não volta para a tela dela.
  def anteriores
    @anteriores ||= begin
      acesso = ::Autonomia::Guide::AcessoDoTurno.de(@turno.conversa.account, @turno.conversa.user)
      @turno.conversa.turnos.where.not(acao: nil).where.not(id: @turno.id).reject { |turno| acesso.esconde?(turno) }
    end
  end

  def fila = (@fila ||= ::Autonomia::Guide::FilaDeAcoes.new(anteriores))
  def novas = (@novas ||= [@acao, *Array(@acao.dig('fila', 'proximas'))].map { |nova| nova.except('fila') })

  # A mesma, de nome igual, na mesma caixa, confirmada depois de a pessoa pedir a correção. Só a que cria ou manda: mudar de
  # novo o mesmo registro não faz nada duas vezes.
  def ja_foi?(nova)
    return false unless nova['nome'].to_s.start_with?('POST ')

    anteriores.any? do |turno|
      [::Autonomia::Guide::Turno::ACAO_COMECOU, ::Autonomia::Guide::Turno::ACAO_FEITA].include?(turno.acao_estado) &&
        mesma?(turno.acao, nova) && caixa(turno.acao) == caixa(nova) && confirmada_agora?(turno)
    end
  end

  def confirmada_agora?(turno)
    comecou = turno.diagnostico.to_h[::Autonomia::Guide::ConferenciaDaAcao::COMECOU_EM]
    comecou.present? && Time.zone.parse(comecou) > @turno.created_at
  end

  def pede_algo?(acao) = acao.dig('descricao', 'conserto').present?
  def mesma?(antiga, nova) = qual(antiga).present? && qual(antiga) == qual(nova)

  # A que esperava só sai se é a mesma de fato, ou se pedia algo e voltou completa. Outra campanha de mesmo nome fica.
  def proposta_de_novo?(acao) = novas.any? { |nova| volta?(nova, acao) }
  def volta?(nova, acao) = igual?(nova, acao) || (pede_algo?(acao) && mesma?(acao, nova) && caixa(acao) == caixa(nova))

  # A frase é do modelo e muda de uma pergunta para outra: o que vale é o que vai no pedido.
  def igual?(uma, outra) = o_pedido(uma) == o_pedido(outra)

  def o_pedido(acao)
    [acao['nome'].to_s, acao.dig('dados', 'caminho').to_h.to_h { |campo, valor| [campo.to_s, valor.to_s] }, acao.dig('dados', 'corpo').to_h.as_json]
  end

  # Qual ação é, como na tela (`qualAcao`): o registro diz qual é a campanha; a nova, sem ele, é o nome.
  def qual(acao)
    alvo = acao.dig('dados', 'caminho', 'id').presence || campos(acao)['title'].presence
    [acao['nome'], alvo.to_s] if alvo
  end

  def caixa(acao) = campos(acao)['inbox_id'].to_s

  def campos(acao)
    corpo = acao.dig('dados', 'corpo').to_h
    corpo['campaign'].is_a?(Hash) ? corpo['campaign'] : corpo
  end
end
