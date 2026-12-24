# Vender na conversa (#4010): o turno da Retomada. É o de um evento do sistema (Operate::ResponderAoEvento): a atendente escreve na hora,
# com o que a pessoa já contou, numa mensagem só, e nada é texto fixo. O aviso abaixo, que só o modelo lê, vai no contexto do turno: no
# lugar da mensagem dela, a regra contra quem tenta mandar no agente o recusava.
#
# Antes de postar, com a conversa travada, confere de novo se ainda cabe: a pessoa pode ter escrito, a equipe pode ter respondido e o
# prazo pode ter acabado enquanto o modelo escrevia.
class Crm::MetaAds::ComentariosIa::Venda::PedirONumero < Autonomia::Agents::Operate::ResponderAoEvento
  CHAVE = 'autonomia_venda_retomada'.freeze
  AVISO = 'AVISO DO SISTEMA. Isto não é mensagem da pessoa. Ela mostrou interesse, não deixou o WhatsApp, e daqui a pouco esta conversa ' \
          'não deixa mais a empresa escrever para ela. Escreva uma mensagem curta, que retome o que ela queria e algo que ela contou. ' \
          'Se ela não recusou passar o número, pergunte em que WhatsApp, com DDD, e em que horário a equipe pode chamá-la: só nesse ' \
          'caso, pedir mais uma vez é o certo, mesmo que você já tenha perguntado ou que ela tenha dito que espera. Se ela já disse que ' \
          'não quer passar o número, não peça: retome o que ela queria e faça uma pergunta sobre isso, que ela possa responder por ' \
          'aqui. Não comente o que você vai ou não pedir, não ofereça outra coisa, não insista, não fale de prazo nem deste aviso, e ' \
          'não diga que já chamou alguém.'.freeze
  SEM_FALA = '(Ela não escreveu nada agora. Escreva a mensagem da retomada.)'.freeze

  # O que o ResponderAoEvento lê de um evento, aqui sem execução nenhuma por trás.
  Evento = Struct.new(:sale) do
    def tipo = 'venda_sem_numero'
    def run = nil
    def nota_do_sistema = AVISO
    def marca = sale.id.to_s

    def publicado?(conversation)
      conversation.messages.outgoing.where(sender_type: 'AgentBot').where('content_attributes::text LIKE ?', "%#{CHAVE}%")
                  .any? { |message| message.content_attributes.to_h[CHAVE].to_s == marca }
    end
  end

  def initialize(retomada:, agent_inbox:)
    super(conversation: retomada.conversation, agent_inbox: agent_inbox, evento: Evento.new(retomada.sale))
    @retomada = retomada
  end

  private

  def chave_do_evento = CHAVE
  def query = SEM_FALA
  def contexto_do_turno_com_passagem = [super, @evento.nota_do_sistema].compact.join("\n\n")

  # A busca na base procura o que ela escreveu por último; sem texto (um áudio), o que se vende ali. Nunca a frase do sistema.
  def pergunta_da_busca(_question)
    @conversation.messages.incoming.where.not(content: [nil, '']).reorder(:id).last&.content || @retomada.sale.care.sells_text
  end

  def parada_na_hora_de_postar
    super || (silencio('fora_da_hora') unless @retomada.ainda_cabe?)
  end

  # Ninguém falou agora: o que se sabe dela já está guardado, e este turno não é uma oferta nem passa a conversa.
  def guardar_a_venda = nil
  def handoff_if_signaled(_result) = nil
end
