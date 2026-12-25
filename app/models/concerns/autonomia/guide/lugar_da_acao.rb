# Onde está agora a ação de um turno, quando outro cartão tomou o lugar do dele (`TrocaNaFila`).
module Autonomia::Guide::LugarDaAcao
  extend ActiveSupport::Concern

  TRAVA_DA_PESSOA = 'autonomia_guide_cartoes'.freeze
  # Cada confirmação entra no fim da lista.
  GUARDAR = 'diagnostico = jsonb_set(diagnostico, ARRAY[:chave], COALESCE(diagnostico -> :chave, CAST(\'[]\' AS jsonb)) || ' \
            'CAST(:valor AS jsonb))'.freeze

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

  # Quando a pessoa tocou no "Sim" deste cartão.
  def confirmada_em
    hora = deu_lugar_a(::Autonomia::Guide::ConferenciaDaAcao::COMECOU_EM)
    Time.zone.parse(hora) if hora.present?
  end

  # Confirmada enquanto o Guia preparava a resposta de `outro`.
  def confirmada_depois_de?(outro) = confirmada_em.present? && confirmada_em > outro.created_at

  # A pessoa confirmou a campanha neste cartão: os que deram lugar a ele ficam sabendo quando e qual, mesmo que a conversa dele
  # seja apagada depois. Sem mexer na data das conversas deles. Com a conversa do meio apagada, quem liga um ao outro é o
  # próprio pedido.
  #
  # O que ainda pergunta também fica sabendo: ele pode dar lugar a outro depois, e aí conta o que já saiu.
  #
  # Se a anotação falha, o envio que a pessoa confirmou segue.
  def contar_aos_antigos
    return if ::Autonomia::Guide::CartaoDaCampanha::Identidade.de(acao).nil?

    vistos = []
    novos = [pedido_id, *::Autonomia::Guide::OutrasConversas.new(self, [acao]).cartoes.map(&:pedido_id)].uniq
    until novos.empty?
      vistos += novos
      novos = que_deram_lugar_a(novos).where.not(pedido_id: vistos).pluck(:pedido_id)
    end
    guardar_a_confirmacao(vistos.without(pedido_id), a_confirmacao)
  rescue StandardError => e
    Rails.logger.warn("[autonomia][guide][turno] contar_aos_antigos pedido=#{pedido_id} #{e.class}")
  end

  # Esta chegou parada (`TrocaNaFila::JA_FOI`), depois do toque: ela também guarda qual já saiu, porque a conversa daquela pode
  # ser apagada.
  def lembrar_a_que_saiu
    return unless acao[::Autonomia::Guide::TrocaNaFila::JA_FOI] && ::Autonomia::Guide::CartaoDaCampanha::Identidade.de(acao)

    marcas = ::Autonomia::Guide::OutrasConversas.new(self, [acao]).ja_confirmada(acao)&.confirmacoes_de(acao)
    update!(diagnostico: diagnostico.to_h.merge(::Autonomia::Guide::TrocaNaFila::CONFIRMADA_NO_NOVO => marcas)) if marcas.present?
  end

  # A deste cartão, se foi nele que a pessoa confirmou, e as que ele guarda dos outros.
  def confirmacoes_de(nova)
    aqui = ::Autonomia::Guide::OutrasConversas::CONFIRMADA.include?(acao_estado)
    [*confirmacoes(::Autonomia::Guide::CartaoDaCampanha::Identidade.de(nova)), (a_confirmacao if aqui)].compact
  end

  # A conversa do cartão novo foi apagada, mas a pessoa já tinha confirmado nele: a campanha está na conta. Sem olhar para
  # ela, o cartão antigo convidaria a pedir de novo, e sairia duas vezes. nil: não confirmou, ou não há campanha.
  #
  # Da última confirmação para a primeira: o "Mandar outra vez" que falhou não criou campanha, e vale a que já tinha saído. Cada
  # uma se acha pelo que foi confirmado: o nome, a hora e a caixa podem ter mudado depois deste cartão.
  #
  # `pedida`: a `Identidade` que a pessoa pede agora. Só vale a confirmação dela, e não a de outra campanha, e só com a conversa
  # em que ela confirmou apagada: senão, quem responde é o cartão de lá (`OutrasConversas#ja_confirmada`).
  def campanha_que_ficou(pedida = nil)
    return if pedida.nil? && (!corrigida? || conversa_do_novo)

    confirmacoes(pedida).reverse.lazy.map { |marca| onde_ficou(marca) }.find { |lugar| lugar.campanha.present? }
  end

  # A campanha que o toque neste cartão criou, mudou ou mandou.
  def onde_esta_a_campanha
    publico = ::Autonomia::Guide::CartaoDaCampanha::Identidade.de(acao)&.marca&.dig('publico')
    ::Autonomia::Guide::CartaoDaCampanha::OndeEsta.new(conversa.account, acao, desde: confirmada_em, publico: publico)
  end

  private

  # Os cartões confirmados antes de #4083 não têm a hora do toque: vale a da proposta, que veio antes dele.
  def a_confirmacao
    em = confirmada_em || created_at
    ::Autonomia::Guide::CartaoDaCampanha::Identidade.de(acao).marca.merge('em' => em.iso8601(6), 'pedido' => pedido_id)
  end

  def confirmacoes(pedida)
    todas = Array(deu_lugar_a(::Autonomia::Guide::TrocaNaFila::CONFIRMADA_NO_NOVO))
    return todas if pedida.nil?

    todas.select { |marca| pedida.mesma?(pedida.class.new(marca)) && !self.class.exists?(pedido_id: marca['pedido']) }
  end

  def onde_ficou(marca)
    dela = acao.merge('dados' => { 'corpo' => { 'title' => marca['nome'], 'inbox_id' => marca['caixa'] } })
    ::Autonomia::Guide::CartaoDaCampanha::OndeEsta.new(conversa.account, dela, desde: Time.zone.parse(marca['em']), publico: marca['publico'])
  end

  # Um por vez, fora de transação: uma resposta nova pode estar com eles travados em outra ordem (`TrocaNaFila#travar`). Quem
  # segura um enquanto espera outro faria os dois se esperarem.
  def guardar_a_confirmacao(pedidos, confirmacao)
    guardar = [GUARDAR, { chave: ::Autonomia::Guide::TrocaNaFila::CONFIRMADA_NO_NOVO, valor: [confirmacao].to_json }]
    pedidos.each { |pedido| self.class.where(pedido_id: pedido).update_all(guardar) } # rubocop:disable Rails/SkipsModelValidations
  end

  def que_deram_lugar_a(pedidos)
    self.class.where(account_id: account_id, user_id: user_id).where(
      'autonomia_guide_turns.diagnostico ->> :corrigida IN (:pedidos) OR autonomia_guide_turns.diagnostico ->> :trocada IN (:pedidos)',
      corrigida: ::Autonomia::Guide::TrocaNaFila::CORRIGIDA, trocada: ::Autonomia::Guide::TrocaNaFila::CHAVE, pedidos: pedidos
    )
  end
end
