# O que as duas voltas do agente com a resposta do seguro têm em comum: a apólice foi lida (`ResponderAoEventoDaCobertura`) e a equipe resolveu
# o que faltava (`Carteira::ComAEquipe::Responder`), as duas sobre o `ResponderAoEvento`.
#
# O AVISO, que só o modelo lê, vai no contexto do turno (#4148): no lugar da mensagem do cliente, a regra contra quem tenta mandar no agente o
# recusava, e o cliente lia a recusa. Ali fica uma frase neutra, e a pergunta está no histórico, com o que ele falou em áudio.
#
# A RESPOSTA QUE NÃO RESPONDE NADA não sai (`DesfechoDaVolta`): vira silêncio, que no turno de evento é falha.
#
# O PDF DA APÓLICE que o turno mandaria e não saiu cala a fala também: ela diria que foi.
module Autonomia::Agents::Operate::VoltaDoSeguro
  Desfecho = ::Autonomia::Agents::Operate::DesfechoDaVolta
  ENTREGA_DO_PDF = ::Autonomia::Agents::Tools::Native::SegurosDoCliente::EntregaDaApolice
  # Depois da segunda ida, calar também é não responder: quem espera é o cliente.
  SEM_RESPOSTA = ['vazio', 'sinal', Desfecho::NAO_RESPONDEU].freeze
  NO_LUGAR_DA_FALA = '(Responda agora a pergunta que ficou aberta.)'.freeze

  private

  # O histórico corta a mensagem longa no fim, e a pergunta costuma estar ali: a que não está inteira nele vem na pergunta.
  def query
    aberta = pergunta_aberta
    aberta.nil? || inteira_no_historico? ? NO_LUGAR_DA_FALA : "#{NO_LUGAR_DA_FALA}\n#{aberta}"
  end

  def inteira_no_historico?
    conversa_com_as_falas.inteira?(@evento.mensagem_id) &&
      mensagem_aberta.content.to_s.length <= ::Autonomia::Agents::Config::MAX_HISTORY_ITEM_CHARS
  end

  def nota = @evento.nota_do_sistema

  def contexto_do_turno_com_passagem = [super, nota].compact.join("\n\n")

  # A busca na base procura a pergunta que ficou aberta, e não a frase acima.
  def pergunta_da_busca(question) = pergunta_aberta || question

  def pergunta_aberta
    return @pergunta_aberta if defined?(@pergunta_aberta)

    falas = ::Autonomia::Agents::Operate::FalaNoHistorico.guardadas([mensagem_aberta].compact).values.flatten(1).map(&:last)
    @pergunta_aberta = [mensagem_aberta&.content, *falas].compact_blank.join("\n").presence
  end

  # A que ele apagou não é mais pergunta, nem a que o histórico já não traz (Carteira::CorteDoHistorico).
  def mensagem_aberta
    return @mensagem_aberta if defined?(@mensagem_aberta)

    achada = ::Carteira::CorteDoHistorico.nesta(@conversation.messages.incoming, @conversation).find_by(id: @evento.mensagem_id)
    @mensagem_aberta = achada if achada && ::Autonomia::Agents::Operate::FalaNoHistorico.do_cliente?(achada)
  end

  def preparar_a_entrega
    super
    delivery.volta = Desfecho.new(insiste: insiste?, consulta: consulta?)
  end

  def insiste? = true

  def consulta? = true

  def motivo_do_silencio(result)
    motivo = super || (Desfecho::NAO_RESPONDEU if delivery.volta&.recusado?)
    SEM_RESPOSTA.include?(motivo) && delivery.volta&.insistiu? ? Desfecho::NEM_DE_NOVO : motivo
  end

  def pdf_antes_no_canal
    super || (silencio('pdf_nao_saiu') if faltou_o_pdf?)
  end

  def faltou_o_pdf?
    cartoes_antes.any? do |cartao|
      ENTREGA_DO_PDF.cartao?(cartao) && ::Autonomia::Agents::Operate::CartoesAntesDaFala.faltou?(@conversation, cartao['token']) &&
        ENTREGA_DO_PDF.motivo_para_nao_postar(cartao, @conversation) != 'ja_saiu'
    end
  end
end
