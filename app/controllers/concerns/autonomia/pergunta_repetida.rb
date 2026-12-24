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

  # A tela segue esperando pelo pedido que já existe. Se a primeira ida parou no meio, ela termina aqui: quem sabe se
  # parou é o `Encaminhamento`, com a conversa travada.
  # `repetida`: o pedido é de antes, e a tela não o toma pelo que está em curso.
  def receber_de_novo(turno)
    aberta = levar_para_a_conversa_aberta(turno)
    if turno.pendente? || turno.status == ::Autonomia::Guide::Turno::FALHOU
      return encaminhar(turno.pedido_id, turno.conversa, turno.conversa.historico(exceto: turno.pedido_id),
                        repetida: true, conversa_id: aberta.id)
    end

    repor_a_resposta(turno.junto_de ? turno.conversa.turnos.find_by(pedido_id: turno.junto_de) : turno)
    aceitar(turno.pedido_id, aberta, turno.junto_de, repetida: true)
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

  # O pedido vence em 30 minutos; a resposta fica no turno. Quem volta depois disso ainda a recebe.
  def repor_a_resposta(turno)
    return if turno.nil? || ::Autonomia::Guide::Pedido.ler(turno.pedido_id, account: Current.account, user: Current.user)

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

  # O turno nasce antes do encaminhamento: se a mensagem entrar no trabalho em curso, ele fica junto daquele pedido
  # (`Turno.juntar`). A conversa nova e o turno, juntos: a ida repetida não deixa uma conversa vazia na lista.
  # -> [turno, histórico], ou nil quando a conversa não é de quem perguntou.
  def abrir_turno
    ::Autonomia::Guide::Turno.transaction do
      conversa = conversa_do_pedido
      next if conversa.nil?

      historico = historico_de(conversa)
      [::Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: pedido_da_tela || SecureRandom.uuid, pergunta: params[:message],
                                       tela: params[:route_context], anexos: params[:anexos]), historico]
    end
  end

  # O trabalho em curso (a mensagem do meio) ou um Guia novo (`Encaminhamento`). Não deu para saber qual: o turno
  # termina em falha — ao reabrir, a conversa mostra o "Tentar de novo" — e a tela diz que não deu.
  def encaminhar(pedido, conversa, historico, extra = {})
    junto_de = ::Autonomia::Guide::Encaminhamento.encaminhar(pedido, conversa: conversa, junto_de: params[:junto_de].to_s,
                                                                     pergunta: pergunta(historico),
                                                                     procurar: params[:acompanha_outro].present?)
    aceitar(pedido, conversa, junto_de, extra)
  rescue ::Autonomia::Guide::Encaminhamento::Ocupado, Redis::BaseError => e
    ::Autonomia::Guide::Turno.falhar(pedido, ::Autonomia::Guide::Registro.new.diagnostico(erro: e.class.name))
    head :service_unavailable
  end

  def aceitar(pedido, conversa, junto_de, extra = {})
    render json: { id: pedido, status: ::Autonomia::Guide::Pedido::PENDENTE, conversa_id: conversa.id,
                   junto_de: junto_de }.compact.merge(extra), status: :accepted
  end
end
