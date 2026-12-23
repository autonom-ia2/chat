# A PESSOA MARCOU A EMPRESA NUM STORY DELA (#4011). O modelo olha o story e declara, num campo da própria resposta, o que a marcação
# é (`CAMPO`: elogio, reclamação ou em dúvida). O que fazer com isso é decidido aqui, e executado no `Operate::ComMarcacaoNoStory`.
#
#   marcacao.leitor = ...     o MessageMedia do turno: diz qual story abriu
#   marcacao.regra            o texto do contexto interno (`Regras`)
#   marcacao.schema(base)     o schema da resposta com o campo
#   marcacao.ler(resposta)    guarda o que o modelo declarou
#   marcacao.valor            o que vale: o declarado, ou NAO_VIU quando nada do story chegou ao modelo
#   marcacao.repetida?        a fala não sai: o agente já falou de uma marcação hoje, e a pessoa não escreveu nada
#   marcacao.nota(...)        qual nota a equipe recebe, ou nil
#
# O valor fica gravado na própria menção: a que já foi tratada não volta no turno seguinte, e é dali que sai se o agente já falou
# hoje. Uma nota por turno.
#
# Só com a flag `agente_sabe_quem_fala`. A Lia, a passagem e o evento ficam fora (`StoryNoTurno.aplica?`).
class Autonomia::Agents::Operate::MarcacaoNoStory
  CAMPO = 'marcacao_no_story'.freeze
  COM_NOTA = 'marcacao_no_story_nota'.freeze
  TIPO = 'story_mention'.freeze
  ELOGIO = 'elogio'.freeze
  RECLAMACAO = 'reclamacao'.freeze
  EM_DUVIDA = 'em_duvida'.freeze
  NAO_VIU = 'nao_viu'.freeze
  NOTAS = { RECLAMACAO => 'complaint_note', EM_DUVIDA => 'unsure_note' }.freeze
  NOTA_DE_QUEM_NAO_VIU = 'not_seen_note'.freeze
  VALORES = [ELOGIO, RECLAMACAO, EM_DUVIDA].freeze
  PROPRIEDADE = {
    type: 'string', enum: VALORES,
    description: 'O que é a marcação no story, pelo que você viu ou ouviu dele e pelo que a pessoa escreveu: `elogio` se elogia ou só ' \
                 'mostra a empresa; `reclamacao` se reclama da empresa; `em_duvida` se não dá para saber. Com mais de uma, a mais ' \
                 'grave. Preencha sempre, mesmo sem resposta a enviar.'
  }.freeze

  attr_writer :leitor

  # As marcações deste turno que ainda não foram tratadas, ou nil sem nenhuma. mensagens: as do turno, as mesmas que o leitor de mídia
  # recebe.
  def self.do_turno(delivery:, mensagens:)
    return unless ::Autonomia::Agents::Operate::StoryNoTurno.aplica?(delivery)

    turno = mensagens.reject { |message| apagada?(message) }
    mencoes = turno.select { |message| mencao?(message) && message.content_attributes[CAMPO].blank? }
    new(delivery: delivery, turno: turno, mencoes: mencoes, ids: mensagens.map(&:id)) if mencoes.any?
  end

  # A ordem em que o leitor de mídia abre o turno: a marcação já tratada vai para o fim, para não tomar da nova a vaga do vídeo.
  def self.novas_primeiro(delivery:, mensagens:)
    return mensagens unless ::Autonomia::Agents::Operate::StoryNoTurno.aplica?(delivery)

    mensagens.partition { |message| !mencao?(message) || message.content_attributes[CAMPO].blank? }.flatten(1)
  end

  def self.mencao?(message)
    message.content_attributes['image_type'] == TIPO
  end

  # A pessoa apagou: `deleted` no Instagram, `deleted_by_contact_at` nos outros canais.
  def self.apagada?(message)
    message.content_attributes.values_at('deleted', 'deleted_by_contact_at').any?
  end

  # Sem o evento de mensagem atualizada: a marca é nossa, não uma mudança da mensagem para o painel e os webhooks. O valor que outro
  # turno já gravou fica: foi ele que tratou a marcação.
  def self.gravar(mencoes, marca)
    mencoes.each do |mencao|
      mencao.with_lock do
        atual = mencao.content_attributes.to_h
        nova = atual[CAMPO].present? ? marca.except(CAMPO) : marca
        mencao.update_columns(content_attributes: atual.merge(nova)) if nova.any? # rubocop:disable Rails/SkipsModelValidations
      end
    end
  end

  # Na entrega em pedaços, quem grava o valor é o ChunkedDeliveryJob, quando o 1º pedaço sai (`no_meta`). Nunca derruba a entrega.
  def self.gravar_do_meta(conversation, meta)
    marca = meta[CAMPO].to_h
    return if marca.empty?

    gravar(conversation.messages.where(id: marca['ids']), CAMPO => marca['valor'])
  rescue StandardError => e
    Rails.logger.warn("[autonomia][operate] marcacao_no_story_falhou conv=#{conversation.id} #{e.class}")
    ChatwootExceptionTracker.new(e, account: conversation.account).capture_exception
  end

  # turno: as mensagens da pessoa que abriram o turno, com as marcações entre elas. ids: os delas e os das apagadas.
  def initialize(delivery:, turno:, mencoes:, ids:)
    @delivery = delivery
    @conversation = delivery.conversation
    @turno = turno
    @mencoes = mencoes
    @ids = ids
  end

  # A pessoa mandou mais alguma coisa, no começo do turno ou no meio dele (#3225: o agente só lê ali texto e áudio). O texto da
  # própria menção é do canal.
  def escreveu?
    !@turno.all? { |message| self.class.mencao?(message) } || (@delivery.lidas_no_turno - @ids).any?
  end

  def so_ela?
    !escreveu?
  end

  def regra
    Regras.texto(stories: @mencoes.map { |mencao| { imagem: imagem(mencao), ouviu: ouviu?(mencao) } },
                 escreveu: escreveu?, ja_agradeceu: hoje.include?(ELOGIO))
  end

  def schema(base)
    formato = base[:schema]
    { name: "#{base[:name]}_marcacao",
      schema: formato.merge(properties: formato[:properties].merge(CAMPO.to_sym => PROPRIEDADE), required: formato[:required] + [CAMPO]) }
  end

  # resposta: o hash do modelo, ou nil quando a IA falhou.
  def ler(resposta)
    @declarado = resposta[CAMPO] if resposta && VALORES.include?(resposta[CAMPO])
  end

  # Sem ver nem ouvir o story, o que o modelo declarou é palpite. Vale só a reclamação que a pessoa escreveu.
  def valor
    @valor ||= percebeu? || (escreveu? && @declarado == RECLAMACAO) ? @declarado || EM_DUVIDA : NAO_VIU
  end

  def reclamacao?
    valor == RECLAMACAO
  end

  def em_duvida?
    valor == EM_DUVIDA
  end

  # Só o agradecimento e a frase de quem não viu são uma vez por dia: a reclamação e a dúvida são sempre tratadas. Depois de uma
  # reclamação, a frase de quem não viu ainda não foi dita.
  def repetida?
    return false if escreveu?

    valor == NAO_VIU ? (hoje - [RECLAMACAO]).any? : valor == ELOGIO && hoje.include?(ELOGIO)
  end

  # Na dúvida, a equipe é chamada pela regra da conta, mesmo que o modelo tenha esquecido. Sem ver o story e sem pergunta, a
  # conversa fica com o agente: só a nota avisa.
  def sinalizar(result)
    result.handoff[:should] = true if em_duvida?
    result.handoff[:should] = false if valor == NAO_VIU && so_ela?
  end

  # -> a chave da nota (`conversations.messages.story_mention`), ou nil. O story que já saiu do ar não gera nota: a equipe também não
  # o abriria. falhou: a IA não respondeu, então ninguém olhou o story.
  def nota(chamou_a_equipe: false, falhou: false)
    no_ar = @mencoes.reject { |mencao| fora_do_ar?(mencao) }
    return if no_ar.empty?

    chave = falhou ? NOTA_DE_QUEM_NAO_VIU : nota_do_valor(no_ar, chamou_a_equipe)
    chave unless ja_tem_nota?(chave)
  end

  def gravar_valor
    self.class.gravar(@mencoes, CAMPO => valor)
  end

  def gravar_nota(chave)
    self.class.gravar(@mencoes, COM_NOTA => chave)
  end

  # Só ids e o rótulo: os argumentos do job vão ao log.
  def no_meta
    { CAMPO => { 'ids' => @mencoes.map(&:id), 'valor' => valor } }
  end

  private

  # O que o agente já fez hoje, no fuso da conta, com as marcações desta pessoa nesta caixa.
  def hoje
    @hoje ||= Message.incoming.where(conversation_id: conversas.select(:id), created_at: inicio_do_dia..)
                     .filter_map { |message| message.content_attributes[CAMPO] }
  end

  def conversas
    Conversation.where(account_id: @conversation.account_id, inbox_id: @conversation.inbox_id, contact_id: @conversation.contact_id)
  end

  def inicio_do_dia
    Time.current.in_time_zone(::Crm::Timezone::Resolver.new(account: @conversation.account).name_or_default).beginning_of_day
  end

  # A equipe já leu sobre todas as marcações deste turno. A reclamação é avisada mesmo depois de outra nota. Lido do banco: outro turno
  # pode ter deixado a nota enquanto a IA respondia.
  def ja_tem_nota?(chave)
    notas = Message.where(id: @mencoes.map(&:id)).map { |mencao| mencao.content_attributes[COM_NOTA] }
    notas.all?(&:present?) && (chave != NOTAS[RECLAMACAO] || notas.include?(chave))
  end

  # A reclamação vem antes de tudo; depois, o story que ficou sem ser visto.
  def nota_do_valor(no_ar, chamou_a_equipe)
    return NOTA_DE_QUEM_NAO_VIU unless reclamacao? || no_ar.all? { |mencao| imagem(mencao) }

    NOTAS[valor] || ('with_message_note' if escreveu? && chamou_a_equipe)
  end

  def percebeu?
    @mencoes.any? { |mencao| imagem(mencao) || ouviu?(mencao) }
  end

  # O número da imagem do story entre as do turno, ou nil quando ela não chegou ao modelo.
  def imagem(mencao)
    mencao.attachments.filter_map { |anexo| @leitor&.vistas.to_a.index(anexo.id)&.next }.first
  end

  def ouviu?(mencao)
    mencao.attachments.any? { |anexo| @leitor&.ouvidos.to_a.include?(anexo.id) }
  end

  def fora_do_ar?(mencao)
    mencao.attachments.any? && mencao.attachments.all? { |anexo| @leitor&.fora_do_ar.to_a.include?(anexo.id) }
  end
end
