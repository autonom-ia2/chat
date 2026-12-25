# A leitura terminou, e o Guia responde sozinho ao que a pessoa pediu (#4082): "por que estou perdendo venda?" não acaba num
# cartão com a contagem. É uma resposta comum do Guia, pelo `Encaminhamento`, na conversa em que a leitura começou: se ele
# estiver no meio de outra pergunta dela, o aviso entra nesse trabalho, como uma mensagem que chega no meio.
#
# O turno não tem pergunta: a pessoa não escreveu nada agora. O `pedido_id` sai da própria revisão, e é por ele que o cartão sabe
# qual resposta esperar e que a mesma leitura não é respondida duas vezes.
#
# O processo pode cair, ou a fila falhar, entre o fim da leitura e o pedido: o turno fica pendente, e o `RevisoesVigiaJob` pede
# a resposta de novo (`retomar`). A pessoa só espera um pouco mais.
class Autonomia::Guide::Revisoes::Conclusao
  TURNO = ::Autonomia::Guide::Turno
  PEDIDO = ::Autonomia::Guide::Pedido
  # Até quando pedir de novo: depois disto o `ChatJob` não teria tempo de responder antes de o pedido vencer.
  PRAZO = 20.minutes

  def initialize(revisao)
    @revisao = revisao
  end

  # Grava o turno junto do fim da revisão, na transação de quem chama: o cartão que vê "concluída" já acha a resposta que vem.
  # Uma falha aqui não desfaz a leitura: os motivos continuam no cartão.
  def abrir
    conversa = @revisao.turno&.conversa
    return if conversa.nil?

    TURNO.transaction(requires_new: true) do
      TURNO.abrir(conversa: conversa, pedido_id: pedido_id, pergunta: '', tela: @revisao.turno.tela)
    end
    # A tela pode vir buscar antes de o Guia começar: ela acha o pedido à espera, e não um que venceu.
    PEDIDO.abrir(account: @revisao.account, user: @revisao.user, id: pedido_id)
  rescue StandardError => e
    registrar(e)
  end

  # Sem turno pendente não há o que pedir. Repetir é seguro: o `Encaminhamento` reconhece o pedido que já anda. Se ele entrar no
  # trabalho em curso, quem o fecha é o fim daquele turno (`ChatJob#encerrar`), como toda mensagem do meio.
  def responder
    return unless turno&.pendente?

    ::Autonomia::Guide::Encaminhamento.encaminhar(pedido_id, conversa: turno.conversa, junto_de: nil, pergunta: pergunta, procurar: true)
  rescue StandardError => e
    registrar(e)
  end

  # O vigia, de tempos em tempos.
  def retomar
    return unless turno&.pendente?
    return responder if turno.created_at >= PRAZO.ago

    TURNO.nao_entrou_na_fila(pedido_id, PEDIDO::TravaOcupada.new) unless ::Autonomia::Guide::Retomada.aberto?(pedido_id)
  end

  # `conclusao`: o pedido em que a resposta chega, para a tela buscar enquanto ele vale; nil quando não há o que esperar.
  # `resposta`: o mesmo pedido, sem prazo: na conversa reaberta, é por ele que o cartão sabe que o Guia já respondeu.
  def para_tela
    turno = self.turno
    return {} if turno.nil?

    pedido = turno.junto_de || turno.pedido_id
    venceu = turno.created_at < PEDIDO::VALIDADE.ago || turno.nao_entrou_na_fila?
    { 'conclusao' => (pedido unless venceu), 'resposta' => pedido }
  end

  private

  def turno = TURNO.find_by(pedido_id: pedido_id)

  # Com a posição: a revisão que continuou de onde parou termina outra vez, e tem outra resposta.
  def pedido_id
    @pedido_id ||= Digest::UUID.uuid_v5(Digest::UUID::OID_NAMESPACE, "autonomia-guide-review-#{@revisao.id}-#{@revisao.posicao}")
  end

  def pergunta
    { 'account_id' => @revisao.account_id, 'user_id' => @revisao.user_id, 'mensagem' => mensagem,
      'historico' => @revisao.turno.conversa.historico(exceto: pedido_id),
      'tela' => @revisao.turno.tela.to_s, 'parametros' => {}, 'contexto_tela' => {}, 'locale' => idioma, 'arquivos' => [] }
  end

  def mensagem
    "[AVISO DA PLATAFORMA, a pessoa não escreveu nada agora: terminou a leitura das conversas \"#{@revisao.titulo}\", id " \
      "#{@revisao.id}, #{@revisao.resumo}#{o_que_ficou}. Os motivos estão em revisar_conversas, acao ler, e cada conversa traz o nome do " \
      'cliente já com o link e, quando há, a frase que mostra o motivo: é por eles que a pessoa sabe de quem se trata, abre e ' \
      "confere. Esta é a hora de responder ao que a pessoa pediu: \"#{@revisao.pedido}\"]"
  end

  # O grupo que não coube inteiro: a resposta é sobre a parte lida.
  def o_que_ficou
    no_grupo = @revisao.selecao['conversas_no_grupo']
    return "; o grupo tem #{no_grupo} conversas, e estas são as mais novas" if no_grupo

    '; o grupo tem outras conversas além destas' if @revisao.selecao['grupo_tem_outras']
  end

  def idioma
    da_pessoa = @revisao.user.ui_settings.to_h['locale'].presence || @revisao.account.locale
    da_pessoa.to_s.presence_in(I18n.available_locales.map(&:to_s)) || I18n.default_locale.to_s
  end

  def registrar(erro)
    Rails.logger.error("[autonomia][guide][revisao] concluir revisao=#{@revisao.id} #{erro.class}")
    nil
  end
end
