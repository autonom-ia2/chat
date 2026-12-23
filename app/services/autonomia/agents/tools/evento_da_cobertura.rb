# A APÓLICE ACABOU DE SER LIDA (#4066): o evento que faz o agente voltar com a resposta que ficou devendo. O cliente perguntou da
# cobertura, a apólice ainda não tinha sido lida, e o agente disse que já respondia (Carteira::SegurosParaOAgente::LENDO).
#
# A MARCA (`marca`, gravada em `CHAVE` na fala) é a idempotência: um pedido de leitura tem uma volta só, mesmo que o cliente tenha
# perguntado duas vezes enquanto ela corria. O pedido novo, de uma leitura que falhou, é outro evento.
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
             'responder por aqui, e passe a conversa para a equipe com a pergunta dele. Não consulte de novo e não deduza a cobertura.'.freeze

  attr_reader :pedida_em

  # apolice: pode ser nil (ela saiu da carteira enquanto era lida).
  def initialize(apolice_id:, apolice:, pedida_em:, lida:)
    @apolice_id = apolice_id
    @apolice = apolice
    @pedida_em = Time.zone.at(pedida_em)
    @lida = lida
  end

  def tipo = TIPO

  def marca = "cobertura:#{@apolice_id}:#{@pedida_em.to_i}"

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
end
