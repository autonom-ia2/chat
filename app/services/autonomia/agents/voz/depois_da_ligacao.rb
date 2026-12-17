# O turno de depois da ligação com a agente de voz (#3606 C1, C4 e E4): quando a ligação acaba, o agente de texto fala
# com o cliente por escrito, uma vez, com a ligação na memória (LinhaDoTempo).
#
# Ele fala quando há o que dizer:
# - C4, sempre: o cliente escreveu durante a ligação (ou logo antes dela) e ninguém respondeu (o texto segurou,
#   Voz::NaLigacao). É resposta a algo que o cliente fez;
# - #3642 A1, sempre: uma ferramenta que a agente chamou na ligação respondeu depois que ela deixou de esperar, ou não
#   respondeu até o fim (Waha::Ligacoes::Ia::EsperaDaFerramenta::TARDIOS). O cliente ouviu que o resultado chegaria por
#   escrito: o resultado vai, sem chamar a ferramenta de novo. A que não respondeu vira "a equipe confere"; a que escreve
#   (a emissão) e não confirmou nunca é repetida, e a equipe é chamada para conferir (DepoisDaLigacaoJob);
# - só com a opção do dono `escreve_depois` (LigacoesDoAgente, desligada por padrão; decisão do Rodrigo, 10/12): o
#   combinado da agente (Voz::Ferramentas::COMBINADO) vai por escrito, e a ligação que caiu (Ia::FimRuim, menos sem
#   crédito) vira um convite para seguir por aqui. Desligada, o combinado fica só no resumo e na nota da equipe.
# - #3759, sempre: na ligação a agente disse que mandou algo por escrito que não saiu (o resumo confere a fala com o
#   que saiu, Waha::Ligacoes::Resumo, `falta_enviar`). O cliente ouviu que já estava no WhatsApp: o turno de depois
#   manda, ou diz com honestidade quando chega. O resumo fica pronto depois do fim: se este turno já tinha terminado sem
#   nada a dizer, o resumo pede de novo (`resumo_pronto!`).
# - #3759, sempre: na ligação a agente ficou de fazer algo pelo cliente (cotar, consultar) e a ligação acabou antes (o
#   resumo, `ficou_por_fazer`). O turno de depois faz por escrito ou diz que a equipe manda; a equipe é avisada.
# Sem nada disso, nada sai. A frase é do modelo (R19): esta classe só conta a ele o que aconteceu (nota_do_sistema).
#
# Quem pede: a Ponte no fim bom (Ia::Ligacao#depois) e o FimRuim no fim ruim. Quem garante que o pedido não se perde: o
# estado no registro (MARCA) e a varredura (Ia::SemPonte#depois_esquecido), que pede de novo o que ficou parado.
# Quem fala: Voz::DepoisDaLigacaoJob, pelo turno de evento (Operate::ResponderDepoisDaLigacao).
class Autonomia::Agents::Voz::DepoisDaLigacao
  MARCA = 'depois_da_ligacao'.freeze
  # A marca da fala no `content_attributes`: "ligacao:<id>". O retry e o pedido repetido acham a fala e não falam de novo.
  CHAVE = 'autonomia_depois_da_ligacao'.freeze
  TIPO = 'ligacao_terminou'.freeze
  PEDIDO = 'pedido'.freeze
  # O pedido que ficou parado mais que isto (o job não rodou ou morreu) é pedido de novo pela varredura.
  PARADO = 2.minutes
  # A última mensagem da conversa quando a ligação acabou (gravada no primeiro pedido): o que chega depois é do turno
  # normal do cliente, que já não é segurado. Sem isto, os dois responderiam a mesma mensagem.
  ATE = 'depois_da_ligacao_ate'.freeze
  # As respostas do texto levam a marca do que responderam: a mensagem (`autonomia_reply_to_message_id`) ou a passagem
  # (ResponderAPassagem::CHAVE). O envio da voz, não.
  RESPOSTAS_DO_TEXTO = ['autonomia_reply_to_message_id', Autonomia::Agents::Operate::ResponderAPassagem::CHAVE].freeze
  # A mensagem que o cliente mandou pouco antes de ligar: o turno dela (o debounce) pode cair já com a ligação em curso
  # e ser segurado. Ela conta como pendente se ninguém a respondeu.
  ANTES = 5.minutes
  # A equipe já foi chamada pelo turno de depois (E4 ou cliente sem resposta): o retry não chama de novo.
  EQUIPE = 'depois_da_ligacao_equipe'.freeze
  Ferramentas = Autonomia::Agents::Voz::Ferramentas

  attr_reader :call

  # Grava o pedido no registro e enfileira o job. Nunca levanta: a falha vai ao log e a varredura pede de novo.
  def self.pedir(call)
    ate = call.meta.to_h[ATE] || call.conversation.messages.maximum(:id).to_i
    call.merge_meta!(MARCA => { 'estado' => PEDIDO, 'em' => Time.zone.now.to_i }, ATE => ate)
    Autonomia::Agents::Voz::DepoisDaLigacaoJob.perform_later(call.id)
  rescue StandardError => e
    Rails.logger.error("[voz] turno de depois não foi pedido call=#{call.id} #{e.class}")
  end

  # O resumo achou o que a agente disse que mandou e não saiu, ou o que ela ficou de fazer e não fez: o turno que já tinha
  # terminado sem nada a dizer é pedido de novo. O que ainda vai rodar lê o mesmo resumo. O que já falou (respondeu o que
  # o cliente escreveu na ligação, antes de o resumo ficar pronto) não fala de novo, mas é pedido para a equipe ficar
  # sabendo: no job, a fala publicada vira 'ja_falou' e a nota leva o que o resumo achou.
  def self.resumo_pronto!(call)
    depois = new(call)
    pedir(call) if depois.agent && depois.resumo_pede_o_turno?
  end

  def resumo_pede_o_turno?
    return false unless falta_enviar || ficou_por_fazer
    return tem_o_que_dizer? if estado == 'nada_a_dizer'

    Autonomia::Agents::Voz::DepoisDaLigacaoJob::FALOU.include?(estado) && !equipe_chamada?
  end

  def initialize(call)
    @call = call
  end

  def conversation
    @call.conversation
  end

  def agent
    @agent ||= Autonomia::Agents::Agent.find_by(id: meta[Waha::Ligacoes::Ia::Atendimento::MARCA], account_id: @call.account_id)
  end

  def tipo = TIPO

  def marca
    "ligacao:#{@call.id}"
  end

  def estado
    meta.dig(MARCA, 'estado')
  end

  # Já teve desfecho: o pedido repetido (a varredura, um job duplicado) não faz nada.
  def encerrado?
    estado.present? && estado != PEDIDO
  end

  # O estado final, com o porquê (falou, nada_a_dizer, inelegivel, fora_da_janela, falhou, sinal...).
  def marcar!(desfecho)
    @call.merge_meta!(MARCA => { 'estado' => desfecho.to_s, 'em' => Time.zone.now.to_i })
    Rails.logger.info("[voz] turno de depois call=#{@call.id} desfecho=#{desfecho}")
  end

  def combinado
    meta[Ferramentas::COMBINADO].to_s.squish.presence
  end

  # O que as ferramentas devolveram depois que a agente deixou de esperar (estado 'saiu'), as que falharam depois disso
  # ('falhou'), e as que não responderam até o fim ('sem_resposta'; 'incerta' é a que escreve, ou a que escreve e falhou
  # no meio).
  def tardios
    Array(meta[Waha::Ligacoes::Ia::EsperaDaFerramenta::TARDIOS]).select { |tardio| tardio.is_a?(Hash) }
  end

  # Os pedidos sem confirmação: a equipe confere se entrou antes de fazer de novo (DepoisDaLigacaoJob).
  # O pedido que a voz não fez (NAO_FEITA) é o mesmo que o resumo descreve em `ficou_por_fazer`, com os dados: ao modelo
  # vai uma ordem só (DA, 13/12).
  def tardios_ao_modelo
    abertos.reject { |tardio| ficou_por_fazer && tardio['estado'] == 'nao_feita' }
  end

  # A saída guardada que não abre vale como falha para os dois: o que o modelo diz e o que a equipe recebe.
  def abertos = Autonomia::Agents::Voz::TardioDaLigacao.abertos(tardios)

  def pedidos_incertos = ferramentas_em('incerta')

  # O que o cliente foi ver e não teve retorno: a equipe responde. Com o turno sem falar (`calou`), também o resultado
  # que chegou, mas não foi mandado, e o pedido que a voz prometeu fazer por escrito ('nao_feita', #3759).
  def consultas_sem_retorno(calou: false)
    ferramentas_em('sem_resposta', 'falhou', *(%w[saiu nao_feita] if calou))
  end

  def ferramentas_em(*estados) = abertos.select { |tardio| estados.include?(tardio['estado']) }.pluck('ferramenta').uniq

  # O que a agente disse na ligação que mandou por escrito e não saiu (o resumo, #3759).
  def falta_enviar
    meta.dig(Waha::Ligacoes::Resumo::CHAVE, 'falta_enviar').to_s.squish.presence
  end

  # O que a agente ficou de fazer na ligação e não fez (o resumo, #3759).
  def ficou_por_fazer
    meta.dig(Waha::Ligacoes::Resumo::CHAVE, 'ficou_por_fazer').to_s.squish.presence
  end

  def depende_da_equipe?
    combinado.present? && meta[Ferramentas::DA_EQUIPE] == true
  end

  def equipe_chamada?
    meta[EQUIPE] == true
  end

  def equipe_chamada!
    @call.merge_meta!(EQUIPE => true)
  end

  # O motivo do fim ruim (Ia::FimRuim::MARCA), ou nil quando a ligação terminou bem.
  def caiu
    meta[Waha::Ligacoes::Ia::FimRuim::MARCA].presence
  end

  # A opção do dono: o agente escreve por conta própria depois da ligação (o combinado, a ligação que caiu).
  def escreve_depois?
    agent&.ligacoes&.dig('escreve_depois') == true
  end

  # O combinado que vai por escrito: só com a opção. Na Lia e no contratado, não (#3642 PR 0): o resumo do pedido já foi
  # por escrito durante a ligação (Voz::Instrucao::MANTIDA), e o combinado repetiria o mesmo pedido.
  def combinado_por_escrito
    combinado if escreve_depois? && !agent.instrucao_mantida?
  end

  # Sem crédito, a mesma chave não escreve (o FimRuim já passou a conversa para a equipe).
  def caiu_sem_credito?
    caiu.present? && Waha::Ligacoes::Ia::FimRuim::ESCREVE.exclude?(caiu.to_sym)
  end

  # A ligação caiu e o agente chama o cliente para seguir por escrito: só com a opção.
  def caiu_e_escreve?
    caiu.present? && !caiu_sem_credito? && escreve_depois?
  end

  # As mensagens do cliente que ninguém respondeu: as da ligação e as de pouco antes dela (ANTES), até o fim dela (ATE),
  # depois da última resposta pública. O que a agente mandou na ligação não é resposta a elas: o texto por escrito
  # (Ferramentas::MARCA_DO_ENVIO) e o material das ferramentas do dono, que sai pelo robô sem responder mensagem.
  # Era o que ela tinha combinado mandar; a pergunta escrita continua pendente.
  def pendentes
    @pendentes ||= begin
      lista = publicas.where(created_at: (@call.created_at - ANTES)..).reorder(:id).to_a
      ultima = lista.rindex { |message| resposta?(message) }
      (ultima ? lista[(ultima + 1)..] : lista).select(&:incoming?)
    end
  end

  # Alguém respondeu as pendentes depois que este turno as leu: o turno normal do cliente (a resposta dele marca a
  # mensagem que respondeu) ou uma pessoa da equipe. Sem combinado e sem queda a mandar, o turno de depois não tem mais o
  # que dizer. O que o próprio turno manda antes da fala (um PDF, um cartão) não conta. Consulta nova, na hora de postar.
  def respondidas?(conversa = conversation)
    return false if pendentes.empty? || escreve_por_si?

    conversa.messages.where(private: false, message_type: :outgoing).where('messages.id > ?', pendentes.last.id)
            .any? { |message| message.sender_type == 'User' || message.content_attributes.to_h.values_at(*RESPOSTAS_DO_TEXTO).any?(&:present?) }
  end

  # A nota desta ligação já está na conversa (um job que morreu depois de anotar e antes de marcar EQUIPE).
  # Pelo começo do texto: a nota para a dona do toque leva a menção dela no fim.
  def anotada?(nota)
    conversation.messages.where(private: true).where('content LIKE ?', "#{Message.sanitize_sql_like(nota)}%")
                .exists?(['messages.id > ?', meta[Waha::Ligacoes::Ia::Ligacao::DESDE].to_i])
  end

  def tem_o_que_dizer?
    return false if caiu_sem_credito?

    pendentes.any? || escreve_por_si?
  end

  # O que vai por escrito mesmo sem mensagem do cliente: o combinado e a queda (com a opção), o resultado tardio.
  def escreve_por_si?
    combinado_por_escrito.present? || caiu_e_escreve? || tardios.any? || falta_enviar.present? || ficou_por_fazer.present?
  end

  def mensagem(conversa = conversation)
    conversa.messages.where('content_attributes::text LIKE ?', "%#{ActiveRecord::Base.sanitize_sql_like(marca)}%")
            .detect { |message| message.content_attributes.to_h[CHAVE].to_s == marca }
  end

  def publicado?(conversa = conversation)
    mensagem(conversa).present?
  end

  # O que o modelo recebe no lugar da mensagem do cliente. Texto para o MODELO, nunca para o cliente.
  def nota_do_sistema
    [
      'AVISO DO SISTEMA SOBRE A LIGAÇÃO DE VOZ DESTA CONVERSA. Isto não é mensagem da pessoa: é o sistema contando o que ' \
      'aconteceu, para você falar com ela agora, por escrito, na sua voz. O que foi dito na ligação está no contexto.',
      como_terminou,
      (do_combinado if combinado_por_escrito),
      *tardios_ao_modelo.map { |tardio| Autonomia::Agents::Voz::TardioDaLigacao.texto(tardio) },
      ("#{FALTA_ENVIAR} \"#{falta_enviar}\"" if falta_enviar),
      ("#{Autonomia::Agents::Voz::TardioDaLigacao::FICOU_POR_FAZER} \"#{ficou_por_fazer}\"" if ficou_por_fazer),
      (DAS_PENDENTES if pendentes.any?),
      FECHO
    ].compact.join("\n")
  end

  TERMINOU = 'A ligação com a pessoa terminou agora.'.freeze
  CAIU = 'A ligação com a pessoa caiu agora, por uma falha técnica do nosso lado, não por causa dela. Escreva para seguir ' \
         'a conversa por aqui, retomando o assunto da ligação, sem culpar a pessoa e sem detalhes técnicos.'.freeze
  DAS_PENDENTES = 'Durante a ligação a pessoa escreveu aqui: são as últimas mensagens dela no histórico. Responda o que ' \
                  'ainda não foi resolvido na ligação.'.freeze
  FALTA_ENVIAR = 'Na ligação você disse à pessoa que já tinha mandado por escrito algo que não chegou. Se você tem aqui ' \
                 'a ferramenta que gera isso, use agora e mande. Se não tiver, ou se ela der erro, peça desculpa em uma ' \
                 'frase e diga que isso ainda não chegou e vai chegar aqui nesta conversa, mandado pela equipe (ela já foi ' \
                 'avisada). Sem explicação técnica e sem pedir nada à pessoa. Nunca diga que já tinha mandado. ' \
                 'O que não chegou:'.freeze
  FECHO = 'O que você mandou por escrito durante a ligação já está no histórico: não repita. Nunca diga que a ligação foi ' \
          'gravada nem que você é uma IA. Se nada precisa ser dito agora, responda só com o sinal de silêncio.'.freeze

  private

  def meta
    @call.meta.to_h
  end

  def publicas
    # #3759: o cartão da ligação da API oficial não é mensagem pendente do cliente nem resposta nossa.
    escopo = Crm::Ai::Ligacoes.sem_cartoes(conversation.messages.where(private: false, message_type: %i[incoming outgoing]))
    meta[ATE].present? ? escopo.where('messages.id <= ?', meta[ATE].to_i) : escopo
  end

  def resposta?(message)
    message.outgoing? && !mandada_na_ligacao?(message)
  end

  def mandada_na_ligacao?(message)
    atributos = message.content_attributes.to_h
    return true if atributos.key?(Ferramentas::MARCA_DO_ENVIO)

    message.sender_type == 'AgentBot' && atributos.values_at(*RESPOSTAS_DO_TEXTO).all?(&:blank?) &&
      message.id > meta[Waha::Ligacoes::Ia::Ligacao::DESDE].to_i
  end

  def como_terminou
    caiu_e_escreve? ? CAIU : TERMINOU
  end

  # O backend do GPT-Live falhou ou não respondeu: a agente disse que mandaria por escrito (EsperaDoApoio, #3759).
  def do_combinado
    "Ao encerrar a ligação, você registrou como combinado: #{JSON.generate(combinado)}. Mande isso por escrito, lembrando " \
      'que foi o combinado na ligação, de um jeito curto e claro.'
  end
end
