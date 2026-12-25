# O mesmo pedido, proposto em outra conversa da mesma pessoa, nesta conta (#4085). Dois cartões do mesmo pedido, um em cada
# conversa, viravam dois envios: a proposta nova toma o lugar da antiga ao nascer (`TrocaNaFila`), e chega parada se a
# antiga já foi confirmada.
#
# O mesmo pedido é o idêntico, a campanha de mesmo nome na mesma caixa, ou a que manda a mesma mensagem às mesmas pessoas na
# mesma hora: quando a pessoa não dá um nome, o Guia inventa um em cada conversa. Campanha diferente não é tocada. Só sai a
# antiga: as que esperavam atrás dela seguem na conversa delas.
class Autonomia::Guide::OutrasConversas
  # A confirmada há mais tempo é outro pedido, a não ser que a hora dela ainda vá chegar.
  RECENTE = 1.day
  CONFIRMADA = [::Autonomia::Guide::Turno::ACAO_COMECOU, ::Autonomia::Guide::Turno::ACAO_FEITA].freeze
  # O fim da rota do que só muda como um registro está. Repetir não manda nada duas vezes, e o registro pode ter mudado desde o
  # primeiro toque: a automação que alguém ligou de novo, o número que caiu outra vez, a campanha remarcada, a etiqueta tirada.
  SO_MUDAM = %w[ligar desligar parar pause resume schedule status comecar seguir reabrir deixar_de_fora
                connect reconnect connection authorization reauthorize_page facebook_login request_code setup_webhook register_webhook
                enable_whatsapp_calling disable_whatsapp_calling set_agent_bot accept reject terminate
                rotate rotate_hmac_token reset_secret reset_access_token trocar_segredo_do_webhook chave saml_settings
                etiqueta tirar bulk_actions undo_labels desfazer cancel reschedule vencedora
                selection pagina instagram receive provider_release].freeze

  # O que vai no pedido, sem a frase, que é do modelo e muda de uma pergunta para outra.
  def self.o_pedido(acao)
    [acao['nome'].to_s, acao.dig('dados', 'caminho').to_h.to_h { |campo, valor| [campo.to_s, valor.to_s] }, acao.dig('dados', 'corpo').to_h.as_json]
  end

  # Feita duas vezes, faz duas coisas: a mensagem, a campanha, a reunião.
  def self.cria_ou_manda?(acao) = acao['nome'].start_with?('POST ') && SO_MUDAM.exclude?(acao['nome'].split('/').last)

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

  # O turno em que a pessoa já confirmou este pedido, ou nil. A campanha que já existe só é o mesmo pedido se for idêntico:
  # mandar agora a que estava agendada é outro.
  def ja_confirmada(nova)
    return unless self.class.cria_ou_manda?(nova)

    igual = nova.dig('dados', 'caminho', 'id').present? ? method(:identico?) : method(:mesmo?)
    confirmadas = os_mesmos.select { |turno| CONFIRMADA.include?(turno.acao_estado) }
    confirmadas.select { |turno| igual.call(turno.acao, nova) }.max_by(&:id) || a_da_apagada(nova)
  end

  # Os cartões do mesmo pedido que já deram lugar a outro.
  def que_deram_lugar = do_mesmo_pedido.select { |turno| turno.corrigida? && @novas.any? { |nova| mesmo?(turno.acao, nova) } }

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

    campanha = ::Autonomia::Guide::CartaoDaCampanha::OndeEsta.new(@turno.conversa.account, turno.acao, desde: turno.confirmada_em)
    turno.acao_estado == ::Autonomia::Guide::Turno::ACAO_COMECOU || !campanha.de_campanha? || campanha.campanha.present? || de_email?(turno.acao)
  end

  def recente?(turno)
    turno.confirmada_em.present? && turno.confirmada_em > RECENTE.ago
  end

  def ainda_vai_sair?(acao)
    hora_futura(acao).present?
  end

  # nil: é para agora, ou a hora já passou.
  def hora_futura(acao)
    Time.zone.parse(self.class.campos(acao)['scheduled_at'].to_s)&.then { |hora| hora if hora.future? }
  rescue ArgumentError
    nil
  end

  # A jornada de e-mail só cria o rascunho, que `OndeEsta` não procura.
  def de_email?(acao) = acao.dig('dados', 'corpo', 'channel') == ::Autonomia::Guide::CartaoDaCampanha::CaixaDoPedido::EMAIL

  def mesmo?(uma, outra)
    identico?(uma, outra) || %i[campanha_de o_que_manda].any? { |qual| send(qual, uma).present? && send(qual, uma) == send(qual, outra) }
  end

  def identico?(uma, outra) = self.class.o_pedido(uma) == self.class.o_pedido(outra)

  # Qual campanha é: a que já existe, pelo registro; a nova, pelo nome e pela caixa, seja qual for o caminho que a cria.
  def campanha_de(acao)
    return unless ::Autonomia::Guide::CartaoDaCampanha::Leitura::MANDAM.include?(acao['nome'])

    id = acao.dig('dados', 'caminho', 'id').presence
    return [id.to_s] if id

    campos = self.class.campos(acao)
    [campos['title'].to_s.strip, campos['inbox_id'].to_s] if campos['title'].present?
  end

  # A campanha nova sem o nome: de onde sai, para quem, o que diz e quando.
  def o_que_manda(acao)
    return unless ::Autonomia::Guide::CartaoDaCampanha::Leitura::MANDAM.include?(acao['nome'])

    campos = self.class.campos(acao)
    mensagem = [(campos['message'] || campos['message_body']).to_s.strip, campos['template_params'].presence]
    return if mensagem.none?(&:present?)

    publico = Array.wrap(campos['audience']).map { |item| item.to_h.values_at('type', 'id').map(&:to_s) }.sort
    [campos['inbox_id'].to_s, publico, acao.dig('dados', 'corpo', 'campaign_import_id').to_s, mensagem, hora_futura(acao)]
  end
end
