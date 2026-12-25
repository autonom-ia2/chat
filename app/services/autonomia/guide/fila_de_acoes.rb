# Várias ações sem desfazer propostas no mesmo turno (#4085): a pessoa responde uma de cada vez, na ordem em que o Guia
# propôs. Antes só a última virava cartão, e o resto do pedido se perdia calado.
#
# Cada uma é uma ação comum, com o próprio turno e o próprio `pedido_id`: a trava, a conferência e o desfecho
# (`AcaoConfirmada`) valem sem regra nova. A primeira fica no turno da pergunta; as outras ganham um turno sem pergunta,
# logo depois dele, que aponta para ele em `diagnostico['fila_de']`.
#
# A campanha a que falta algo (`CartaoDaCampanha`) fica por último: o botão dela leva a pessoa de volta à conversa, e o que
# viesse depois sairia da vista.
#
# A tela recebe a da vez no `acao` de sempre, e as que faltam em `acao.fila`: { posicao, total, proximas }.
class Autonomia::Guide::FilaDeAcoes
  CHAVE = 'fila_de'.freeze

  class << self
    # -> o `acao` da resposta. Uma proposta só sai como sempre saiu. `paradas`: as que ficam depois de todas (`TrocaNaFila`).
    def montar(propostas, paradas = [])
      na_ordem = propostas.partition { |proposta| proposta.dig(:descricao, :conserto).nil? }.flatten(1) + paradas
      return na_ordem.first if na_ordem.size < 2

      primeira, *proximas = na_ordem.map.with_index(1) { |proposta, posicao| proposta.merge(fila: { posicao: posicao, total: na_ordem.size }) }
      proximas = proximas.map { |proposta| proposta.reverse_merge(pedido_id: SecureRandom.uuid) }
      primeira.merge(fila: primeira[:fila].merge(proximas: proximas))
    end

    # O `acao` que fica no turno: as próximas têm o turno delas.
    def sem_proximas(acao)
      return acao if acao.blank? || acao[:fila].blank?

      acao.merge(fila: acao[:fila].except(:proximas))
    end

    # Um turno para cada próxima, com a marca de acesso do turno da pergunta. A hora é a dele, na ordem: assim ficam antes
    # do que a pessoa escreveu enquanto o Guia trabalhava. A que veio de outra fila (`TrocaNaFila`) muda de lugar, com a marca dela
    # e com o que já saiu do mesmo pedido.
    def guardar(turno, acao)
      proximas = acao.present? ? Array(acao.dig(:fila, :proximas)) : []
      proximas.each.with_index(1) do |proxima, lugar|
        dela = ::Autonomia::Guide::Turno.find_or_initialize_by(conversa: turno.conversa, pedido_id: proxima[:pedido_id])
        marca = (dela.persisted? ? dela : turno).diagnostico.to_h
                                                .slice(::Autonomia::Guide::AcessoDoTurno::CHAVE, ::Autonomia::Guide::TrocaNaFila::CONFIRMADA_NO_NOVO)
        dela.update!(
          account_id: turno.account_id, user_id: turno.user_id, status: ::Autonomia::Guide::Turno::PRONTO, resposta: '',
          acao: proxima.except(:pedido_id), created_at: turno.created_at + Rational(lugar, 1_000_000),
          diagnostico: marca.merge(CHAVE => turno.pedido_id)
        )
      end
    end
  end

  # `turnos`: os de uma conversa, na ordem.
  def initialize(turnos)
    @filas = turnos.select(&:acao).group_by(&:da_pergunta)
  end

  # Ainda há uma antes dela sem resposta.
  def espera_a_vez?(turno)
    turno.fila_de.present? && turno.acao_estado.nil? && fila_de(turno).take_while { |outro| outro != turno }.any?(&:acao_aberta?)
  end

  # As que a tela mostra depois desta, sem buscar de novo. Só a última aberta à vista as leva: com duas sem desfecho
  # conhecido, a mesma próxima apareceria duas vezes.
  def proximas(turno)
    return [] unless turno.acao.present? && turno == fila_de(turno).select(&:acao_aberta?).reject { |outro| espera_a_vez?(outro) }.last

    fila_de(turno).select { |outro| espera_a_vez?(outro) }.map { |outro| { 'pedido_id' => outro.pedido_id, **outro.acao } }
  end

  private

  def fila_de(turno) = @filas.fetch(turno.da_pergunta, [])
end
