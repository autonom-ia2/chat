# O CARTÃO "ANTES DA FALA" (#3273, T11): o PDF da cotação de auto (`SeguroAuto::EntregaDaCotacao`) sai ANTES da resposta
# do turno (aceite do produto: "o PDF, seguido das opções"), e não depois da âncora como os outros cartões
# (`CartoesDoTurno`). Só os cartões com `posicao: 'antes'` passam por aqui; nenhum cartão de hoje tem essa chave.
#
# QUANDO: sob o lock da conversa, logo antes de criar a 1ª mensagem da resposta, e só nesse momento. Então o PDF sai só
# se a resposta sai: o turno superado, o silêncio ou a pessoa que respondeu param antes, e o cartão não sai. E sai na
# mesma transação da resposta: se a resposta falha, os dois voltam juntos. Pontos de chamada:
#   - clássico e voz: o `Responder`, dentro do lock, depois das guardas e antes de postar o texto ou o áudio;
#   - em pedaços: o `Responder` põe só as REFERÊNCIAS (tipo, chave, token; os argumentos do job vão ao log) na marca do
#     1º pedaço (`no_primeiro_pedaco`), e o `ChunkedDeliveryJob`, sob o lock do pedaço 0, os posta antes dele.
# Sem cartão `antes` (todo agente que não é o contratado Justos), nenhum dos dois chama esta classe: nada muda.
#
# UMA VEZ SÓ: cada mensagem leva o token do cartão (`autonomia_cartao_token`, o mesmo formato do `CartoesDoTurno`), e o
# cartão já postado não sai de novo (`postada?`), no retry do turno ou do pedaço. Cartão que não pode sair (a cotação
# sumiu, outro plano foi gravado depois, o PDF sumiu) é descartado com `cartao_descartado`. Erro ao postar não impede a
# resposta: cada cartão roda num savepoint (o erro de banco não envenena a transação da resposta), e o erro fica no log
# com ids e a classe e em `cartao_nao_enviado` motivo=erro_ao_postar.
class Autonomia::Agents::Operate::CartoesAntesDaFala
  CartoesDoTurno = ::Autonomia::Agents::Operate::CartoesDoTurno
  # As entregas dos cartões `antes`, pelo tipo. Cartão `antes` de outro tipo é descartado (`tipo_desconhecido`).
  ENTREGAS = [::Autonomia::Agents::Tools::Native::SeguroAuto::EntregaDaCotacao].freeze
  # A chave da marca do 1º pedaço com as referências dos cartões `antes`.
  NO_PRIMEIRO_PEDACO = 'autonomia_cartoes_antes'.freeze
  FALHAS_AO_POSTAR = [ActiveRecord::ActiveRecordError, ActiveStorage::FileNotFoundError].freeze

  class << self
    # Posta cada cartão, na ordem. Quem chama tem o lock da conversa e só chama com cartão (`cartoes.any?`). -> nil.
    def postar!(conversation:, cartoes:, sender_id:, agent_id:, msg:)
      postador = new(conversation: conversation, sender_id: sender_id, agent_id: agent_id, msg: msg)
      cartoes.each { |cartao| postador.postar_um!(cartao) }
      nil
    end

    # Já há na conversa a mensagem deste cartão? O `LIKE` é a peneira (`content_attributes` em produção é JSON dentro de
    # texto, e `->>` não o lê); quem decide é o atributo, como em `CartoesDoTurno#postada`.
    def postada?(conversation, token)
      conversation.messages.outgoing.where(sender_type: 'AgentBot')
                  .where('content_attributes::text LIKE ?', "%#{ActiveRecord::Base.sanitize_sql_like(token.to_s)}%")
                  .any? { |message| message.content_attributes.to_h[CartoesDoTurno::TOKEN].to_s == token.to_s }
    end

    # Os pedaços com as referências dos cartões `antes` na marca do 1º. Sem cartão, os pedaços como vieram.
    def no_primeiro_pedaco(chunks, cartoes)
      return chunks if cartoes.empty?

      primeiro = chunks.first
      referencias = cartoes.map { |cartao| cartao.slice(*CartoesDoTurno::REFERENCIA) }
      [primeiro.merge('marca' => primeiro['marca'].to_h.merge(NO_PRIMEIRO_PEDACO => referencias))] + chunks.drop(1)
    end

    # As referências dos cartões `antes` na marca de um pedaço. [] sem elas.
    def do_pedaco(marca)
      Array(marca.to_h[NO_PRIMEIRO_PEDACO]).select { |cartao| cartao.is_a?(Hash) && cartao['token'].present? }
    end
  end

  def initialize(conversation:, sender_id:, agent_id:, msg:)
    @conversation = conversation
    @sender_id = sender_id
    @agent_id = agent_id
    @msg = msg
  end

  def postar_um!(cartao)
    motivo = @conversation.transaction(requires_new: true) { motivo_ou_postar!(cartao) }
    descartar(motivo) if motivo
  rescue *FALHAS_AO_POSTAR => e
    nao_enviado(e)
  end

  private

  # -> nil quando postou (ou o cartão já tinha saído); senão o motivo de não postar. Num método próprio: o `return`
  # daqui não sai do bloco da transação.
  def motivo_ou_postar!(cartao)
    entrega = ENTREGAS.find { |classe| classe.cartao?(cartao) }
    return 'tipo_desconhecido' if entrega.nil?
    return if self.class.postada?(@conversation, cartao['token'])

    motivo = entrega.motivo_para_nao_postar(cartao, @conversation)
    return motivo if motivo

    entrega.new(conversation: @conversation, cotacao: entrega.cotacao_do(cartao, @conversation), sender_id: @sender_id,
                atributos: { 'autonomia_agent_id' => @agent_id, CartoesDoTurno::TOKEN => cartao['token'] }).postar!
    nil
  end

  def descartar(motivo)
    CartoesDoTurno.descartados(conversation_id: @conversation.id, agent: @agent_id, msg: @msg, motivo: motivo)
  end

  def nao_enviado(erro)
    Rails.logger.warn("[autonomia][operate] cartao_antes_nao_enviado conv=#{@conversation.id} msg=#{@msg} #{erro.class.name}")
    ::Autonomia::Agents::Operate::TelemetriaDoTurno.registrar(:cartao_nao_enviado, conversation_id: @conversation.id, msg: @msg,
                                                                                   motivo: 'erro_ao_postar')
  end
end
