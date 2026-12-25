# A leitura terminou, e o Guia responde sozinho ao que a pessoa pediu (#4082): "por que estou perdendo venda?" não acaba num
# cartão com a contagem. É uma resposta comum do Guia, pelo `Encaminhamento`, na conversa em que a leitura começou: se ele
# estiver no meio de outra pergunta dela, o aviso entra nesse trabalho, como uma mensagem que chega no meio.
#
# O turno não tem pergunta: a pessoa não escreveu nada agora. O `pedido_id` sai da própria revisão, e é por ele que o cartão sabe
# qual resposta esperar e que a mesma leitura não é respondida duas vezes.
class Autonomia::Guide::Revisoes::Conclusao
  TURNO = ::Autonomia::Guide::Turno

  def initialize(revisao)
    @revisao = revisao
  end

  # Grava o turno junto do fim da revisão, na transação de quem chama: o cartão que vê "concluída" já acha a resposta que vem.
  # Uma falha aqui não desfaz a leitura: os motivos continuam no cartão.
  def abrir
    conversa = @revisao.turno&.conversa
    return if conversa.nil?

    @historico = conversa.historico
    @turno = TURNO.transaction(requires_new: true) do
      TURNO.abrir(conversa: conversa, pedido_id: pedido_id, pergunta: '', tela: @revisao.turno.tela)
    end
  rescue StandardError => e
    registrar(e)
  end

  def responder
    return if @turno.nil?

    ::Autonomia::Guide::Encaminhamento.encaminhar(pedido_id, conversa: @turno.conversa, junto_de: nil, pergunta: pergunta, procurar: true)
  rescue StandardError => e
    registrar(e)
    TURNO.nao_entrou_na_fila(pedido_id, e)
  end

  # O pedido em que a resposta chega, para a tela buscar enquanto ele vale. nil quando não há o que esperar.
  def pedido_na_tela
    turno = TURNO.where(created_at: ::Autonomia::Guide::Pedido::VALIDADE.ago..).find_by(pedido_id: pedido_id)
    return if turno.nil? || turno.nao_entrou_na_fila?

    turno.junto_de || turno.pedido_id
  end

  private

  # Com a posição: a revisão que continuou de onde parou termina outra vez, e tem outra resposta.
  def pedido_id
    @pedido_id ||= Digest::UUID.uuid_v5(Digest::UUID::OID_NAMESPACE, "autonomia-guide-review-#{@revisao.id}-#{@revisao.posicao}")
  end

  def pergunta
    { 'account_id' => @revisao.account_id, 'user_id' => @revisao.user_id, 'mensagem' => mensagem, 'historico' => @historico,
      'tela' => @revisao.turno.tela.to_s, 'parametros' => {}, 'contexto_tela' => {}, 'locale' => idioma, 'arquivos' => [] }
  end

  def mensagem
    "[AVISO DA PLATAFORMA, a pessoa não escreveu nada agora: terminou a leitura das conversas \"#{@revisao.titulo}\", id " \
      "#{@revisao.id}, #{@revisao.resumo}. Os motivos, com o trecho e o link de cada conversa, estão em revisar_conversas, acao " \
      "ler. Esta é a hora de responder ao que a pessoa pediu: \"#{@revisao.pedido}\"]"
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
