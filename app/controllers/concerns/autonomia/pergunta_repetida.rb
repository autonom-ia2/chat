# A mesma pergunta mandada duas vezes ao Guia é uma só (#4083). A internet caiu depois que ela saiu, a tela não soube
# se ela chegou, e a pessoa tocou em "Tentar de novo": a tela manda outra vez com o id que ela mesma sorteou.
module Autonomia::PerguntaRepetida
  extend ActiveSupport::Concern

  private

  # Só o formato de id que o banco aceita; o resto vira nil, e o servidor sorteia.
  def pedido_da_tela
    ::Autonomia::Guide::Turno.type_for_attribute(:pedido_id).cast(params[:pedido_id].to_s)
  end

  def pergunta_repetida
    ::Autonomia::Guide::Turno.de(Current.account, Current.user).find_by(pedido_id: pedido_da_tela) if pedido_da_tela
  end

  # A tela segue esperando pelo pedido que já existe. Se a primeira ida parou antes de o Guia receber, ela termina aqui.
  # `repetida`: o pedido é de antes, e a tela não o toma pelo que está em curso.
  def receber_de_novo(turno)
    aberta = levar_para_a_conversa_aberta(turno)
    if chegou_ao_guia?(turno)
      repor_a_resposta(turno)
      return aceitar(turno.pedido_id, aberta, turno.junto_de, repetida: true)
    end

    ::Autonomia::Guide::Turno.reabrir(turno.pedido_id)
    encaminhar(turno.pedido_id, turno.conversa, turno.conversa.historico(exceto: turno.pedido_id))
  end

  # A primeira ida abriu uma conversa sem a tela saber, e a pessoa seguiu em outra: a pergunta vem para onde ela está,
  # e a conversa que ficou vazia sai da lista. -> a conversa em que a tela continua.
  def levar_para_a_conversa_aberta(turno)
    dela = turno.conversa
    aberta = ::Autonomia::Guide::Conversa.de(Current.account, Current.user).find_by(id: params[:conversa_id]) || dela
    return aberta if aberta == dela

    # Travadas, na ordem em que o fim do turno as grava: o que outra aba escrever nela agora espera, e não some junto.
    turno.with_lock do
      dela.lock!
      unless dela.turnos.where.not(id: turno.id).exists?
        turno.update!(conversa: aberta)
        dela.reload.destroy!
      end
    end
    aberta
  end

  # O turno falhou com o pedido ainda pendente: ele foi gravado e não entrou na fila.
  def chegou_ao_guia?(turno)
    return true unless [::Autonomia::Guide::Turno::PENDENTE, ::Autonomia::Guide::Turno::FALHOU].include?(turno.status)

    pedido = pedido_guardado(turno)
    return false if pedido.nil?

    turno.status == ::Autonomia::Guide::Turno::PENDENTE || pedido['status'] != ::Autonomia::Guide::Pedido::PENDENTE
  end

  # O pedido vence em 30 minutos; a resposta fica no turno. Quem volta depois disso ainda a recebe.
  def repor_a_resposta(turno)
    return if pedido_guardado(turno)

    ::Autonomia::Guide::Pedido.abrir(account: Current.account, user: Current.user, id: turno.pedido_id)
    ::Autonomia::Guide::Pedido.concluir(turno.pedido_id, resposta_guardada(turno))
  end

  # Como a conversa reaberta a mostra: com o acesso que a pessoa tem hoje. A ação já decidida não volta a pedir o sim.
  def resposta_guardada(turno)
    guardado = turno.conversa.para_tela['turnos'].find { |outro| outro['pedido_id'] == turno.pedido_id }.to_h
    campos = %w[artigos execucao tarefa graficos revisao junto_de]
    campos << 'acao' if guardado['acao_estado'].blank?
    guardado.slice(*campos).merge('text' => guardado['resposta'], 'navigations' => guardado['navegacoes'],
                                  'available' => guardado['status'] == ::Autonomia::Guide::Turno::PRONTO,
                                  'retido' => guardado['status'] == ::Autonomia::Guide::Turno::RETIDO).compact
  end

  def pedido_guardado(turno)
    ::Autonomia::Guide::Pedido.ler(turno.pedido_id, account: Current.account, user: Current.user)
  end

  def aceitar(pedido, conversa, junto_de, extra = {})
    render json: { id: pedido, status: ::Autonomia::Guide::Pedido::PENDENTE, conversa_id: conversa.id,
                   junto_de: junto_de }.compact.merge(extra), status: :accepted
  end
end
