# A pergunta ao Guia que chega: vira turno na conversa e segue para quem responde. A mesma pergunta mandada duas vezes
# (a internet caiu no meio) é uma só (#4083).
module Autonomia::AbrePerguntaAoGuia
  extend ActiveSupport::Concern

  private

  # O trabalho em curso (a mensagem do meio) ou um Guia novo (`Encaminhamento`). Não deu para saber qual: o turno
  # termina em falha — ao reabrir, a conversa mostra o "Tentar de novo" — e a tela diz que não deu.
  def encaminhar(pedido, conversa, historico)
    junto_de = ::Autonomia::Guide::Encaminhamento.encaminhar(pedido, conversa: conversa, junto_de: params[:junto_de].to_s,
                                                                     pergunta: pergunta(historico),
                                                                     procurar: pedido_da_tela.present?)
    aceitar(pedido, conversa, junto_de)
  rescue ::Autonomia::Guide::Encaminhamento::Ocupado, Redis::BaseError => e
    ::Autonomia::Guide::Turno.falhar(pedido, ::Autonomia::Guide::Registro.new.diagnostico(erro: e.class.name))
    head :service_unavailable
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

  def aceitar(pedido, conversa, junto_de)
    render json: { id: pedido, status: ::Autonomia::Guide::Pedido::PENDENTE, conversa_id: conversa.id,
                   junto_de: junto_de }.compact, status: :accepted
  end

  # Só o formato de id que o banco aceita; o resto vira nil, e o servidor sorteia.
  def pedido_da_tela = ::Autonomia::Guide::Turno.type_for_attribute(:pedido_id).cast(params[:pedido_id].to_s)

  def pergunta_repetida
    ::Autonomia::Guide::Turno.de(Current.account, Current.user).find_by(pedido_id: pedido_da_tela) if pedido_da_tela
  end

  # O pedido já existe: a tela segue esperando por ele. Se a primeira ida parou antes da fila, ela termina aqui.
  def receber_de_novo(turno)
    pedido = turno.pedido_id
    return aceitar(pedido, turno.conversa, turno.junto_de) unless parou_no_caminho?(turno)

    ::Autonomia::Guide::Turno.reabrir(pedido)
    encaminhar(pedido, turno.conversa, turno.conversa.historico(exceto: pedido))
  end

  # Sem resposta, e ninguém vai trabalhar nele: nem o vigia o conhece, nem a tela tem um desfecho para buscar.
  def parou_no_caminho?(turno)
    (turno.pendente? || turno.status == ::Autonomia::Guide::Turno::FALHOU) &&
      !::Autonomia::Guide::Retomada.aberto?(turno.pedido_id) && !::Autonomia::Guide::Pedido.encerrado?(turno.pedido_id)
  end
end
