# A APÓLICE ACABOU DE SER LIDA (#4066): o evento que faz o agente voltar com a resposta que ficou devendo. O cliente perguntou da
# cobertura ou da parcela, ou pediu o PDF (`assunto`; Carteira::Coberturas::ASSUNTOS), a apólice ainda não tinha sido lida, e o
# agente disse que já respondia (Carteira::SegurosParaOAgente::LENDO).
#
# A MARCA (`marca`, gravada em `CHAVE` na fala) é a idempotência: um pedido de leitura tem uma volta só por assunto, mesmo que o
# cliente tenha perguntado duas vezes enquanto ela corria. O pedido novo, de uma leitura que falhou, é outro evento.
#
# QUANDO CALAR (`motivo_para_calar`): a volta já saiu, o próprio agente já respondeu num turno do cliente (`entregue!`), ele prometeu
# de novo, para uma leitura mais nova (`prometida!`), uma pessoa da equipe respondeu depois da pergunta, ou a conversa foi encerrada.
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
             'responder por aqui, e passe a conversa para a equipe com a pergunta dele. Não deduza a cobertura. Se você consultar os ' \
             'seguros e as coberturas vierem, responda por elas e não fale da equipe.'.freeze
  PARCELA_LIDA = 'As parcelas da apólice%<bem>s foram lidas. Consulte os seguros do cliente de novo, com `parcela` true, e responda ' \
                 'agora, numa mensagem curta, a pergunta da parcela que ficou aberta, sem cumprimentar de novo e sem falar de sistema.'.freeze
  PARCELA_NAO_LIDA = 'A apólice%<bem>s não diz as parcelas, ou não deu para ler. Diga numa frase que você não achou isso na apólice e ' \
                     'que a equipe vai responder por aqui, e passe a conversa para a equipe com a pergunta dele. Não invente valor nem ' \
                     'data.'.freeze
  PDF_VAI_JUNTO = 'O PDF da apólice%<bem>s que o cliente pediu vai junto com esta resposta. Diga isso numa frase curta, sem ' \
                  'cumprimentar de novo, sem consultar nada e sem falar de sistema.'.freeze
  SEM_O_PDF = 'O PDF da apólice%<bem>s que o cliente pediu precisa da equipe antes de sair. Diga numa frase que a equipe já manda por ' \
              'aqui e passe a conversa para a equipe com o pedido dele.'.freeze
  NOTAS = { Carteira::Coberturas::COBERTURA => [LIDA, NAO_LIDA], Carteira::Coberturas::PARCELA => [PARCELA_LIDA, PARCELA_NAO_LIDA],
            Carteira::Coberturas::PDF => [PDF_VAI_JUNTO, SEM_O_PDF] }.freeze

  ENTREGUE = 'autonomia:cobertura_entregue:%<conversa>s:%<marca>s'.freeze
  PROMETIDA = 'autonomia:%<assunto>s_prometida:%<conversa>s:%<apolice>s'.freeze
  # O que a volta em espera ainda pode precisar conferir, mesmo com a fila atrasada.
  GUARDA = 1.day
  # Por onde se acha a fala de um turno (`Delivery#turno`): a da mensagem do cliente ou a da passagem entre agentes.
  FALA_DO_TURNO = { 'mensagem' => 'autonomia_reply_to_message_id', 'passagem' => Autonomia::Agents::Operate::ResponderAPassagem::CHAVE }.freeze

  attr_reader :apolice, :assunto, :pedida_em, :lida, :de_novo

  # O evento do pedido de leitura que está no seguro agora.
  def self.do_pedido(apolice, assunto = Carteira::Coberturas::COBERTURA)
    new(apolice_id: apolice.id, apolice: apolice, assunto: assunto, pedida_em: apolice.coberturas_pedidas_em.to_i, lida: false)
  end

  # apolice: pode ser nil (ela saiu da carteira enquanto era lida). mensagem_id: a pergunta do cliente. de_novo: ele
  # disse que o PDF não chegou, e quer outro.
  def initialize(apolice_id:, apolice:, pedida_em:, lida:, assunto: Carteira::Coberturas::COBERTURA, mensagem_id: nil, de_novo: false) # rubocop:disable Metrics/ParameterLists
    @apolice_id = apolice_id
    @apolice = apolice
    @assunto = assunto
    @pedida_em = Time.zone.at(pedida_em)
    @lida = lida
    @mensagem_id = mensagem_id
    @de_novo = de_novo
  end

  def tipo = TIPO

  def marca = "#{@assunto}:#{@apolice_id}:#{@pedida_em.to_i}"

  # -> o rótulo do motivo, ou nil quando a volta ainda é devida.
  def motivo_para_calar(conversa)
    return 'resolvida' if conversa.resolved?
    return 'ja_publicado' if publicado?(conversa)
    return 'ja_respondida' if respondida?(conversa)
    return 'prometida_de_novo' if prometida_de_novo?(conversa)

    'pessoa_respondeu' if Autonomia::Agents::Operate::PessoaDaEquipe.respondeu_depois?(conversa, @mensagem_id)
  end

  # `turno` (`Delivery#turno`) teve a resposta em mãos. Só vale como resposta se ESSE turno falou (`respondida?`).
  def entregue!(conversa, turno)
    return if respondida?(conversa)

    Redis::Alfred.set(chave_da_entrega(conversa), turno, ex: GUARDA.to_i)
  end

  # O agente disse ao cliente que volta com esta leitura: a volta de uma leitura anterior da mesma apólice não é mais devida.
  def prometida!(conversa)
    Redis::Alfred.set(chave_da_promessa(conversa), marca, ex: GUARDA.to_i)
  end

  # O `LIKE` é a peneira; quem decide é o atributo.
  def publicado?(conversa)
    conversa.messages.where('content_attributes::text LIKE ?', "%#{ActiveRecord::Base.sanitize_sql_like(marca)}%")
            .any? { |mensagem| mensagem.content_attributes.to_h[CHAVE].to_s == marca }
  end

  # O que o modelo recebe no lugar da mensagem do cliente.
  def nota_do_sistema
    bem = @apolice && Carteira::BemSemPlaca.new(@apolice).texto
    [AVISO, format(NOTAS.fetch(@assunto)[@lida ? 0 : 1], bem: (" (#{bem})" if bem))].join("\n")
  end

  private

  def respondida?(conversa)
    tipo, id = Redis::Alfred.get(chave_da_entrega(conversa)).to_s.split(':', 2)
    chave = FALA_DO_TURNO[tipo]
    return false if chave.nil?

    conversa.messages.outgoing.where(sender_type: 'AgentBot', private: false, created_at: @pedida_em..)
            .any? { |fala| fala.content_attributes.to_h[chave].to_s == id && !fala.failed? }
  end

  def prometida_de_novo?(conversa)
    ultima = Redis::Alfred.get(chave_da_promessa(conversa))
    ultima.present? && ultima != marca
  end

  def chave_da_entrega(conversa) = format(ENTREGUE, conversa: conversa.id, marca: marca)

  def chave_da_promessa(conversa) = format(PROMETIDA, assunto: @assunto, conversa: conversa.id, apolice: @apolice_id)
end
