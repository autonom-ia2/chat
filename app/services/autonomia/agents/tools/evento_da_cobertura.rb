# A APÓLICE ACABOU DE SER LIDA (#4066): o evento que faz o agente voltar com a resposta que ficou devendo. O cliente perguntou da
# cobertura, a apólice ainda não tinha sido lida, e o agente disse que já respondia (Carteira::SegurosParaOAgente::LENDO).
#
# A MARCA (`marca`, gravada em `CHAVE` na fala) é a idempotência: um pedido de leitura tem uma volta só, mesmo que o cliente tenha
# perguntado duas vezes enquanto ela corria. O pedido novo, de uma leitura que falhou, é outro evento.
#
# QUANDO CALAR (`motivo_para_calar`): a volta já saiu, o próprio agente já respondeu num turno do cliente (`entregue!`), uma pessoa
# da equipe respondeu depois da pergunta, ou a conversa foi encerrada.
#
# `lida`: false quando a leitura não deu certo. Aí o agente avisa e chama a equipe: o cliente não fica esperando.
class Autonomia::Agents::Tools::EventoDaCobertura
  CHAVE = 'autonomia_evento_da_cobertura'.freeze
  TIPO = 'cobertura_lida'.freeze
  AVISO = 'AVISO DO SISTEMA SOBRE A APÓLICE QUE VOCÊ ESTAVA OLHANDO. Isto não é mensagem da pessoa: é o sistema avisando que você já ' \
          'pode responder.'.freeze
  LIDA = 'A apólice%<bem>s foi lida. Consulte os seguros do cliente de novo e responda agora, numa mensagem curta, a pergunta que ' \
         'ficou aberta, sem cumprimentar de novo e sem falar de sistema.'.freeze
  NAO_LIDA = 'Não deu para ler a apólice%<bem>s. Diga numa frase que você não conseguiu confirmar isso na apólice e que a equipe vai ' \
             'responder por aqui, e passe a conversa para a equipe com a pergunta dele. Não deduza a cobertura.'.freeze

  ENTREGUE = 'autonomia:cobertura_entregue:%<conversa>s:%<marca>s'.freeze

  attr_reader :pedida_em, :lida

  # O evento do pedido de leitura que está no seguro agora.
  def self.do_pedido(apolice)
    new(apolice_id: apolice.id, apolice: apolice, pedida_em: apolice.coberturas_pedidas_em.to_i, lida: false)
  end

  # apolice: pode ser nil (ela saiu da carteira enquanto era lida). mensagem_id: a pergunta do cliente.
  def initialize(apolice_id:, apolice:, pedida_em:, lida:, mensagem_id: nil)
    @apolice_id = apolice_id
    @apolice = apolice
    @pedida_em = Time.zone.at(pedida_em)
    @lida = lida
    @mensagem_id = mensagem_id
  end

  def tipo = TIPO

  def marca = "cobertura:#{@apolice_id}:#{@pedida_em.to_i}"

  # -> o rótulo do motivo, ou nil quando a volta ainda é devida.
  def motivo_para_calar(conversa)
    return 'resolvida' if conversa.resolved?
    return 'ja_publicado' if publicado?(conversa)
    return 'ja_respondida' if respondida?(conversa)

    'pessoa_respondeu' if Autonomia::Agents::Operate::PessoaDaEquipe.respondeu_depois?(conversa, @mensagem_id)
  end

  # O turno do cliente já teve as coberturas em mãos. Só vale como resposta se ele falou depois disso (`respondida?`).
  def entregue!(conversa)
    Redis::Alfred.set(chave_da_entrega(conversa), Time.current.to_f, ex: 1.hour.to_i)
  end

  # O `LIKE` é a peneira; quem decide é o atributo.
  def publicado?(conversa)
    conversa.messages.where('content_attributes::text LIKE ?', "%#{ActiveRecord::Base.sanitize_sql_like(marca)}%")
            .any? { |mensagem| mensagem.content_attributes.to_h[CHAVE].to_s == marca }
  end

  # O que o modelo recebe no lugar da mensagem do cliente.
  def nota_do_sistema
    bem = @apolice && Carteira::BemSemPlaca.new(@apolice).texto
    [AVISO, format(@lida ? LIDA : NAO_LIDA, bem: (" (#{bem})" if bem))].join("\n")
  end

  private

  def respondida?(conversa)
    desde = Redis::Alfred.get(chave_da_entrega(conversa))
    desde.present? && conversa.messages.outgoing.exists?(sender_type: 'AgentBot', private: false, created_at: Time.zone.at(desde.to_f)..)
  end

  def chave_da_entrega(conversa) = format(ENTREGUE, conversa: conversa.id, marca: marca)
end
