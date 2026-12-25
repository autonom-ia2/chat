# Onde está agora a ação de um turno, quando outro cartão tomou o lugar do dele (`TrocaNaFila`).
module Autonomia::Guide::LugarDaAcao
  extend ActiveSupport::Concern

  TRAVA_DA_PESSOA = 'autonomia_guide_cartoes'.freeze

  class_methods do
    # Uma troca de cartões por vez para cada pessoa, em qualquer conversa dela. Sem isto, duas respostas no mesmo instante
    # não veriam o cartão uma da outra, e o mesmo pedido ficava com dois.
    #
    # A ordem das travas é uma só em todos os caminhos: esta, os turnos e, por último, as conversas. O toque e o "Não" travam só
    # o turno deles e a conversa dele.
    def na_vez_da_pessoa(user_id)
      transaction do
        connection.execute(sanitize_sql_array(['SELECT pg_advisory_xact_lock(hashtext(?), ?)', TRAVA_DA_PESSOA, user_id]))
        yield
      end
    end
  end

  # Deu lugar a outro turno com a mesma ação antes de a pessoa a ver (`TrocaNaFila`).
  def trocada?
    acao_estado == self.class::ACAO_CANCELADA && deu_lugar_a(::Autonomia::Guide::TrocaNaFila::CHAVE).present?
  end

  # A pessoa pediu outra hora, ou completou o que faltava, e a mesma ação voltou em outro cartão.
  def corrigida? = deu_lugar_a(::Autonomia::Guide::TrocaNaFila::CORRIGIDA).present?

  # O turno em que a ação deste está agora. O mesmo pedido, quando ela não mudou de lugar.
  def onde_esta_a_acao
    return self if !trocada? || corrigida?

    conversa.turnos.find_by(pedido_id: deu_lugar_a(::Autonomia::Guide::TrocaNaFila::CHAVE))&.onde_esta_a_acao || self
  end

  # A conversa em que está o cartão que vale no lugar deste. nil: ela foi apagada.
  def conversa_do_novo
    novo = self.class.find_by(user_id: user_id, account_id: account_id, pedido_id: deu_lugar_a(::Autonomia::Guide::TrocaNaFila::CORRIGIDA))
    novo = novo&.onde_esta_a_acao
    novo&.corrigida? ? novo.conversa_do_novo : novo&.conversation_id
  end

  def deu_lugar_a(chave) = diagnostico.is_a?(Hash) ? diagnostico[chave] : nil

  # O cartão que vale está em outra conversa: a tela diz isso e leva até ele.
  def mudou_de_conversa
    conversa_nova = conversa_do_novo
    return {} if conversa_nova == conversation_id

    { 'mudou' => { 'conversa_id' => conversa_nova, 'onde_ver' => (campanha_que_ficou&.tela if conversa_nova.nil?) }.compact }
  end

  # A conversa do cartão novo foi apagada, mas a pessoa já tinha confirmado nele: a campanha está na conta. Sem olhar para
  # ela, o cartão antigo convidaria a pedir de novo, e sairia duas vezes. nil: não há campanha.
  def campanha_que_ficou
    return if acao.dig('dados', 'caminho', 'id').present? || !corrigida? || conversa_do_novo

    lugar = ::Autonomia::Guide::CartaoDaCampanha::OndeEsta.new(conversa.account, acao)
    lugar if lugar.de_campanha? && lugar.campanha.present? && lugar.campanha.created_at > created_at
  end
end
