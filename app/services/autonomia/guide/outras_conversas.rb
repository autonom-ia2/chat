# O mesmo pedido, proposto em outra conversa da mesma pessoa, nesta conta (#4085). Dois cartões do mesmo pedido, um em cada
# conversa, viravam dois envios: a proposta nova toma o lugar da antiga ao nascer (`TrocaNaFila`), e chega parada se a
# antiga já foi confirmada.
#
# O mesmo pedido é o idêntico, ou a campanha de mesmo nome na mesma caixa. Campanha diferente não é tocada. Só sai a antiga:
# as que esperavam atrás dela seguem na conversa delas.
class Autonomia::Guide::OutrasConversas
  # A confirmada há mais tempo é outro pedido, a não ser que a hora dela ainda vá chegar.
  RECENTE = 1.day
  CONFIRMADA = [::Autonomia::Guide::Turno::ACAO_COMECOU, ::Autonomia::Guide::Turno::ACAO_FEITA].freeze

  # O que vai no pedido, sem a frase, que é do modelo e muda de uma pergunta para outra.
  def self.o_pedido(acao)
    [acao['nome'].to_s, acao.dig('dados', 'caminho').to_h.to_h { |campo, valor| [campo.to_s, valor.to_s] }, acao.dig('dados', 'corpo').to_h.as_json]
  end

  def self.campos(acao)
    corpo = acao.dig('dados', 'corpo').to_h
    corpo['campaign'].is_a?(Hash) ? corpo['campaign'] : corpo
  end

  # `turno`: o da pergunta de agora. `novas`: as propostas dele.
  def initialize(turno, novas)
    @turno = turno
    @novas = novas
  end

  # As que o toque ainda pode mandar, e as que ele está mandando agora: `TrocaNaFila` trava junto com as da conversa.
  def a_travar = os_mesmos.reject { |turno| turno.corrigida? || turno.acao_estado == ::Autonomia::Guide::Turno::ACAO_FEITA }

  # O turno em que a pessoa já confirmou este pedido, ou nil. Só o que cria ou manda: mudar de novo o mesmo registro não faz
  # nada duas vezes.
  def ja_confirmada(nova)
    return unless nova['nome'].start_with?('POST ')

    os_mesmos.select { |turno| CONFIRMADA.include?(turno.acao_estado) && mesmo?(turno.acao, nova) }.max_by(&:id) || a_da_apagada(nova)
  end

  # A proposta nova que toma o lugar de cada antiga.
  def trocas
    a_travar.reject { |turno| CONFIRMADA.include?(turno.acao_estado) }
            .index_with { |turno| @novas.find { |nova| mesmo?(turno.acao, nova) } }
  end

  private

  # A pessoa confirmou em outra conversa e a apagou: quem conta é o cartão que tinha dado lugar àquele, aqui ou em outra.
  def a_da_apagada(nova)
    do_mesmo_pedido.select { |turno| mesmo?(turno.acao, nova) && !acesso.esconde?(turno) }.reverse.find do |turno|
      nova_na_conta?(turno.campanha_que_ficou&.campanha)
    end
  end

  def nova_na_conta?(campanha)
    campanha.present? && (campanha.created_at > RECENTE.ago || campanha.scheduled_at&.future? == true)
  end

  def os_mesmos
    @os_mesmos ||= do_mesmo_pedido.where.not(conversation_id: @turno.conversation_id).select do |turno|
      @novas.any? { |nova| mesmo?(turno.acao, nova) } && vale?(turno) && !acesso.esconde?(turno)
    end
  end

  def acesso = (@acesso ||= ::Autonomia::Guide::AcessoDoTurno.de(@turno.conversa.account, @turno.conversa.user))

  def do_mesmo_pedido
    nomes = @novas.pluck('nome')
    nomes |= ::Autonomia::Guide::CartaoDaCampanha::Leitura::MANDAM if nomes.intersect?(::Autonomia::Guide::CartaoDaCampanha::Leitura::MANDAM)
    ::Autonomia::Guide::Turno.where(account_id: @turno.account_id, user_id: @turno.user_id)
                             .where("autonomia_guide_turns.acao ->> 'nome' IN (?)", nomes).order(:id)
  end

  # A que ainda espera o toque vale sempre. A confirmada, enquanto for a mesma coisa para a pessoa: a campanha cancelada ou
  # apagada pode ser pedida de novo.
  def vale?(turno)
    return true unless CONFIRMADA.include?(turno.acao_estado)
    return false unless recente?(turno) || ainda_vai_sair?(turno.acao)

    campanha = ::Autonomia::Guide::CartaoDaCampanha::OndeEsta.new(@turno.conversa.account, turno.acao)
    turno.acao_estado == ::Autonomia::Guide::Turno::ACAO_COMECOU || !campanha.de_campanha? || campanha.campanha.present? || de_email?(turno.acao)
  end

  def recente?(turno)
    comecou = turno.diagnostico.to_h[::Autonomia::Guide::ConferenciaDaAcao::COMECOU_EM]
    comecou.present? && Time.zone.parse(comecou) > RECENTE.ago
  end

  def ainda_vai_sair?(acao)
    hora = self.class.campos(acao)['scheduled_at']
    hora.present? && Time.zone.parse(hora.to_s)&.future? == true
  rescue ArgumentError
    false
  end

  # A jornada de e-mail só cria o rascunho, que `OndeEsta` não procura.
  def de_email?(acao) = acao.dig('dados', 'corpo', 'channel') == ::Autonomia::Guide::CartaoDaCampanha::CaixaDoPedido::EMAIL

  def mesmo?(uma, outra)
    return true if self.class.o_pedido(uma) == self.class.o_pedido(outra)

    campanha_de(uma).present? && campanha_de(uma) == campanha_de(outra)
  end

  # Qual campanha é: a que já existe, pelo registro; a nova, pelo nome e pela caixa, seja qual for o caminho que a cria.
  def campanha_de(acao)
    return unless ::Autonomia::Guide::CartaoDaCampanha::Leitura::MANDAM.include?(acao['nome'])

    id = acao.dig('dados', 'caminho', 'id').presence
    return [id.to_s] if id

    campos = self.class.campos(acao)
    [campos['title'].to_s.strip, campos['inbox_id'].to_s] if campos['title'].present?
  end
end
