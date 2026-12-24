# Vender na conversa (#4010): o botão "Começar a vender", tudo ou nada. Guarda o que a dona vende no cuidado e deixa alguém nosso
# respondendo o Direct (Atendente). O que falhar não deixa agente, vínculo nem venda pela metade.
#
# Mudar o texto é a mesma entrada: a data de começo fica. `parar!` guarda o texto e deixa a atendente onde está. Quem muda o cuidado é
# conferido pelo controller do alvo.
class Crm::MetaAds::ComentariosIa::Venda::Comecar
  VENDA = Crm::MetaAds::ComentariosIa::Venda
  Error = Crm::MetaAds::ComentariosIa::Painel::Error
  # O que o sistema grava no cuidado sem ninguém ter mexido na oferta.
  MUDA_SOZINHO = %w[updated_at read_old_at post_ids network public_answers_count].freeze
  Resultado = Struct.new(:agente, :criou, :broken_link, keyword_init: true)

  # painel: o do post ou anúncio. account_user: quem tocou.
  def initialize(painel:, account_user:)
    @painel = painel
    @account_user = account_user
    @inbox = painel.caixa_do_direct
  end

  # O cuidado como está, só em impressão digital, porque vai na fila: é como o ComecarJob sabe que ninguém mexeu nele depois do pedido.
  # nil sem cuidado.
  def self.impressao(cuidado)
    cuidado && VENDA.impressao(cuidado.attributes.except(*MUDA_SOZINHO).to_json)
  end

  # mostrado: quem a tela disse que ia entrar no Direct (Atendente). ainda: do ComecarJob, recebe o cuidado já travado e diz se o pedido ainda
  # vale; se não, `care_changed`, e nada é feito. O bloco liga o cuidado, quando o toque também começa a responder os comentários; roda na
  # mesma transação.
  def call(sells_text:, mostrado: nil, ainda: nil, &ligar)
    @texto = sells_text.to_s.strip
    @ainda = ainda
    raise Error, 'not_on' unless ligar || cuidando?

    atendente = VENDA::Atendente.new(inbox: @inbox, account_user: @account_user, mostrado: mostrado)
    conferir!(atendente)
    @lido = VENDA::LerOTexto.new(account: @inbox.account, texto: @texto).call
    entrada = atendente.entrar!(antes: -> { travar_o_cuidado!(ligar) }) { vender! }
    Resultado.new(agente: entrada.agente, criou: entrada.acao == 'cria', broken_link: @lido.broken_link)
  rescue ActiveRecord::RecordInvalid => e
    raise Error, "invalid_#{e.record.errors.attribute_names.first}"
  rescue ActiveRecord::RecordNotFound
    raise Error, 'not_on'
  end

  # Espera quem está começando e lê o cuidado de novo: o que nasceu enquanto ela parava também para. No anúncio sem cuidado que a Meta não
  # mostra, não se sabe a caixa, e quem segura é a trava do alvo. desistindo: o servidor ainda tentava num post sem cuidado, e tirar o pedido
  # já parou.
  def self.parar!(painel, desistindo: false)
    inbox = painel.caixa_do_direct
    ActiveRecord::Base.transaction do
      VENDA::Atendente.travar_a_caixa!(inbox) if inbox
      cuidado = painel.travar_o_cuidado!
      raise Error, 'not_on' unless cuidado || desistindo

      cuidado&.update!(selling_since: nil)
    end
  end

  private

  def conferir!(atendente)
    atendente.conferir!
    raise Error, 'invalid_sells_text' unless @texto.length.between?(1, Crm::MetaAdsCommentCare::SELLS_TEXT_LIMIT)
  end

  def cuidando?
    @painel.cuidado&.status == 'on'
  end

  # O outro toque pode ter mudado o cuidado enquanto este esperava: lido de novo e já travado, porque o que valia antes de a IA ler o texto
  # pode não valer mais.
  def travar_o_cuidado!(ligar)
    cuidado = @painel.travar_o_cuidado!
    raise Error, 'care_changed' unless @ainda.nil? || @ainda.call(cuidado)

    ligar&.call
    raise Error, 'not_on' unless cuidando?
  end

  def vender!
    @painel.cuidado.update!(sells_text: @texto, sells_excerpts: @lido.excerpts, inbox_id: @inbox.id,
                            selling_since: @painel.cuidado.selling_since || Time.current)
  end
end
