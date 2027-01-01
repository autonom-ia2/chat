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
    if ainda_vai_ao_guia?(turno)
      return encaminhar(turno.pedido_id, turno.conversa, turno.conversa.historico(exceto: turno.pedido_id),
                        { repetida: true, conversa_id: aberta.id }, mensagem: com_as_juntas(turno))
    end

    quem_responde = turno.junto_de ? turno.conversa.turnos.find_by(pedido_id: turno.junto_de) : turno
    repor_o_desfecho(quem_responde) if quem_responde
    aceitar(turno.pedido_id, aberta, turno.junto_de, repetida: true)
  end

  # A pergunta seguinte cobre as mensagens que a pessoa escreveu antes dela (`ChatJob#seguir`): vão todas outra vez.
  def com_as_juntas(turno)
    juntas = turno.conversa.turnos.select { |outro| outro.junto_de == turno.pedido_id }.sort_by(&:id)
    [*juntas.map(&:pergunta), params[:message].to_s].join("\n\n")
  end

  # A primeira ida abriu uma conversa sem a tela saber, e a pessoa seguiu em outra: a pergunta vem para onde ela está,
  # com as ações da fila dela (`FilaDeAcoes`), e a conversa que ficou vazia sai da lista. -> a conversa em que a tela
  # continua.
  def levar_para_a_conversa_aberta(turno)
    dela = turno.conversa
    aberta = ::Autonomia::Guide::Conversa.de(Current.account, Current.user).find_by(id: params[:conversa_id]) || dela
    return aberta if aberta == dela

    # Travadas, na ordem em que o fim do turno as grava: o que outra aba escrever nela agora espera, e não some junto.
    ::Autonomia::Guide::Turno.na_vez_da_pessoa(turno.user_id) do
      turno.lock!
      da_pergunta = [turno, *da_fila(turno).lock]
      dela.lock!
      unless dela.turnos.where.not(id: da_pergunta.map(&:id)).exists?
        da_pergunta.each { |outro| outro.update!(conversa: aberta) }
        dela.reload.destroy!
      end
    end
    aberta
  end

  # Os turnos das outras ações que o Guia propôs nesta resposta, na ordem.
  def da_fila(turno)
    turno.conversa.turnos.da_mesma_pergunta(turno).where.not(id: turno.id)
  end

  # Em andamento, ou sem ninguém ter trabalhado nela: o `Encaminhamento` diz qual. A que o Guia começou e falhou, ou se
  # perdeu até o pedido vencer, pode ter mexido na conta: não se refaz, e a tela recebe o desfecho.
  def ainda_vai_ao_guia?(turno)
    return turno.nao_entrou_na_fila? unless turno.pendente?

    pedido_guardado(turno).present? || turno.created_at >= ::Autonomia::Guide::Pedido::VALIDADE.ago
  end

  # O pedido vence em 30 minutos; o desfecho fica no turno, e quem volta depois disso ainda o recebe. O trabalho que
  # terminou sem fechar o pedido também sai daqui, em vez de deixar a tela esperando.
  #
  # O `ChatJob` pode estar nesse fim agora: com mensagem na fila, é ele quem sabe da pergunta seguinte, e fecha o pedido.
  def repor_o_desfecho(turno)
    return por_as_acoes_em_dia(turno) unless falta_desfecho?(turno)

    ::Autonomia::Guide::Pedido.com_trava(turno.pedido_id) { fechar_com_o_guardado(turno) if falta_desfecho?(turno) }
  rescue ::Autonomia::Guide::Pedido::TravaOcupada
    Rails.logger.info("[autonomia][guide][pergunta_repetida] o job ainda encerra pedido=#{turno.pedido_id}")
  end

  # O pedido que ainda não venceu guarda a proposta como ela saiu. Se a pessoa já a respondeu em outra aba, a tela recebe o
  # que falta responder.
  def por_as_acoes_em_dia(turno)
    guardado = pedido_guardado(turno)
    return if turno.acao.blank? || guardado['status'] != ::Autonomia::Guide::Pedido::PRONTO

    em_dia = resposta_guardada(turno).slice('acao', 'da_fila')
    ::Autonomia::Guide::Pedido.concluir(turno.pedido_id, guardado.except('status', 'acao', 'da_fila').merge(em_dia))
  end

  def falta_desfecho?(turno)
    guardado = pedido_guardado(turno)
    return true if guardado.nil?

    turno.respondido? && guardado['status'] == ::Autonomia::Guide::Pedido::PENDENTE && !::Autonomia::Guide::Pedido.tem_fila?(turno.pedido_id)
  end

  # O pendente que venceu perdeu o processo que cuidava dele: a falha fica no turno, e a conversa reaberta a mostra.
  def fechar_com_o_guardado(turno)
    if turno.pendente?
      ::Autonomia::Guide::Turno.falhar(turno.pedido_id, ::Autonomia::Guide::Registro.new.diagnostico(erro: 'pedido_vencido'))
      turno.reload
    end
    ::Autonomia::Guide::Pedido.abrir(account: Current.account, user: Current.user, id: turno.pedido_id)
    return ::Autonomia::Guide::Pedido.falhar(turno.pedido_id, resposta_guardada(turno)) if trabalho_falhou?(turno)

    ::Autonomia::Guide::Pedido.concluir(turno.pedido_id, resposta_guardada(turno))
  end

  # O Guia fora do ar tem frase própria na tela.
  def trabalho_falhou?(turno)
    turno.status == ::Autonomia::Guide::Turno::FALHOU && !turno.fora_do_ar?
  end

  # Como a conversa reaberta a mostra: com o acesso que a pessoa tem hoje. A ação já decidida não volta a pedir o sim.
  def resposta_guardada(turno)
    na_tela = turno.conversa.para_tela['turnos'].index_by { |outro| outro['pedido_id'] }
    guardado = na_tela[turno.pedido_id].to_h
    campos = %w[artigos execucao tarefa graficos revisao anotacoes junto_de]
    campos << 'acao' if guardado['acao_estado'].blank?
    guardado.slice(*campos).merge('text' => guardado['resposta'], 'navigations' => guardado['navegacoes'],
                                  'available' => guardado['status'] == ::Autonomia::Guide::Turno::PRONTO,
                                  'retido' => guardado['status'] == ::Autonomia::Guide::Turno::RETIDO,
                                  'da_fila' => cartoes_da_fila(turno, na_tela)).compact
  end

  # Com várias ações, os cartões que não vão em `acao`: a primeira, se já foi decidida, e as outras que estão à vista. A que
  # espera a vez vai junto da que está na frente dela.
  def cartoes_da_fila(turno, na_tela)
    outras = da_fila(turno).pluck(:pedido_id)
    primeira = na_tela[turno.pedido_id].to_h.slice('pedido_id', 'acao', 'acao_estado', 'acao_resultado')
    return if outras.empty? || primeira.empty?

    decidida = primeira.merge('status' => ::Autonomia::Guide::Turno::PRONTO, 'resposta' => '') if primeira['acao_estado'].present?
    [decidida, *na_tela.values_at(*outras)].compact.presence
  end

  def pedido_guardado(turno)
    ::Autonomia::Guide::Pedido.ler(turno.pedido_id, account: Current.account, user: Current.user)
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
  def encaminhar(pedido, conversa, historico, extra = {}, mensagem: params[:message].to_s)
    junto_de = ::Autonomia::Guide::Encaminhamento.encaminhar(pedido, conversa: conversa, junto_de: params[:junto_de].to_s,
                                                                     pergunta: pergunta(historico, mensagem),
                                                                     procurar: params[:acompanha_outro].present?)
    aceitar(pedido, conversa, junto_de, extra)
  rescue ::Autonomia::Guide::Encaminhamento::Ocupado, Redis::BaseError => e
    ::Autonomia::Guide::Turno.nao_entrou_na_fila(pedido, e)
    head :service_unavailable
  end

  def aceitar(pedido, conversa, junto_de, extra = {})
    render json: { id: pedido, status: ::Autonomia::Guide::Pedido::PENDENTE, conversa_id: conversa.id,
                   junto_de: junto_de }.compact.merge(extra), status: :accepted
  end
end
