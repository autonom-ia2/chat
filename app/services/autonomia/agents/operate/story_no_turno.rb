# O STORY DE QUE A PESSOA FALA (#4011): a resposta a um story da empresa e o story que ela compartilhou no Direct. O agente recebe
# a imagem junto das fotos do turno e, como dado do turno, de quem é o story e o que fazer quando ele não abre.
#
#   story.imagens    as fotos, para entrar depois das que a pessoa mandou
#   story.regra      o texto do contexto interno (`Regras`), ou nil sem story
#   story.resposta?  neste turno a pessoa respondeu a um story? Só lê o banco: serve antes de decidir se o agente responde
#
# Nada fica guardado (`StoryPeloLink`). O story da empresa em vídeo vai pela capa, pedida à Meta com a conexão da caixa. "E o
# azul?", no turno seguinte: enquanto o último story da conversa tiver menos de 24 horas, ele é aberto de novo; se não abrir, vale o
# que já foi dito, e nada é acrescentado.
#
# Só com a flag `agente_sabe_quem_fala`. A Lia (`insurance_quote`) fica fora. A menção num story é lida com as fotos do turno
# (`MessageMedia`) e tratada pela `MarcacaoNoStory`, não aqui. Falha na leitura não derruba o turno.
class Autonomia::Agents::Operate::StoryNoTurno
  StoryPeloLink = ::Autonomia::Agents::Operate::StoryPeloLink
  TIPO = 'ig_story'.freeze
  RESPOSTA = 'ig_story_reply'.freeze
  FORA = %w[insurance_quote].freeze
  VALE_POR = 24.hours
  # Um prazo só para todos os stories do turno, com a ida à Meta. Ao abrir de novo, ninguém espera por isso: o prazo é curto.
  PRAZO_S = 20
  PRAZO_DE_NOVO_S = 5
  PRAZO_DA_META_S = 5
  CAPA = 'media_type,media_url,thumbnail_url'.freeze

  # resposta: é a resposta a um story da empresa? foto: a imagem para o modelo, ou nil quando não abriu. capa: o que se pediu à
  # Meta foi só a capa. mensagens: de quais mensagens com texto deste turno ele é o assunto (1 é a primeira).
  Visto = Struct.new(:resposta, :foto, :capa, :mensagens, keyword_init: true) do
    def so_a_capa?
      foto.present? && capa
    end
  end

  # O story deste turno, ou nil: sem a flag, com a Lia, na passagem e no evento, que não têm mensagem nova da pessoa.
  # recentes: a janela da conversa, em ordem. fotos: quantas fotos dela já vão ao modelo.
  def self.do_turno(delivery:, recentes:, fotos:)
    new(delivery: delivery, recentes: recentes, fotos: fotos) if aplica?(delivery)
  end

  # Vale também para a marcação num story (`MarcacaoNoStory`).
  def self.aplica?(delivery)
    return false if delivery.turno_da_passagem? || delivery.turno_de_evento? || FORA.include?(delivery.agent_inbox.agent.agent_type)

    ::Crm::Relacao.proxima_ligada?(delivery.conversation.account)
  end

  # O turno é a rajada da pessoa: a saudação automática da caixa, que sai logo depois do primeiro story, não o torna antigo.
  def initialize(delivery:, recentes:, fotos:)
    turno = ::Autonomia::Agents::Operate::RajadaDoCliente.mensagens(recentes)
    @conversation = delivery.conversation
    @agent = delivery.agent_inbox.agent
    @turno = turno.map(&:id)
    @escritas = turno.select { |message| message.content.present? }.map(&:id)
    @recentes = recentes.select { |message| message.incoming? && message.created_at > VALE_POR.ago }.map(&:id)
    @fotos = fotos
  end

  def resposta?
    deste_turno.any? { |anexo| resposta_a_story?(anexo) }
  end

  def imagens
    vistos.filter_map(&:foto)
  end

  def regra
    Regras.texto(vistos, fotos: @fotos, de_novo: deste_turno.empty?) if vistos.any?
  end

  private

  def vistos
    @vistos ||= deste_turno.any? ? ver(deste_turno, PRAZO_S) : de_novo
  end

  # A menção num story também conta como o último: depois dela, o story de antes não é mais o assunto.
  def de_novo
    ultimo = anexos.last
    return [] if vagas.zero? || ultimo.nil? || ultimo.file_type != TIPO

    ver([ultimo], PRAZO_DE_NOVO_S).select(&:foto)
  end

  # Os stories do turno, cada um uma vez: duas perguntas sobre o mesmo story não ocupam duas vagas.
  def deste_turno
    @deste_turno ||= por_story.map { |_, repetidos| repetidos.last }
  end

  # Os anexos do turno, juntos por story, na ordem em que cada story apareceu.
  def por_story
    @por_story ||= anexos.select { |anexo| anexo.file_type == TIPO && @turno.include?(anexo.message_id) }
                         .group_by { |anexo| story_id(anexo) || anexo.external_url }
  end

  def mensagens(anexo)
    por_story.values.find { |repetidos| repetidos.include?(anexo) }.to_a
             .filter_map { |repetido| @escritas.index(repetido.message_id)&.next }.uniq
  end

  def anexos
    @anexos ||= Attachment.where(message_id: @turno | @recentes, file_type: [TIPO, StoryPeloLink::TIPO])
                          .includes(:message).order(:message_id, :id)
                          .reject { |anexo| anexo.message.content_attributes['deleted_by_contact_at'] }
  end

  def resposta_a_story?(anexo)
    anexo.message.content_attributes['image_type'] == RESPOSTA
  end

  def story_id(anexo)
    anexo.message.content_attributes['story_id'].presence if resposta_a_story?(anexo)
  end

  # A vaga é da imagem, não do story: o que não abriu não tira o lugar do próximo.
  def ver(anexos, prazo)
    ate_em = prazo.seconds.from_now
    livres = vagas
    anexos.map do |anexo|
      visto = livres.positive? ? abrir(anexo, ate_em) : nao_abriu(anexo)
      livres -= 1 if visto.foto
      visto.tap { visto.mensagens = mensagens(anexo) }
    end
  end

  # Um story que falha de um jeito inesperado conta como não aberto: o agente precisa saber que não o viu. O log leva só a classe:
  # a mensagem do erro pode trazer o link, que dá acesso à mídia.
  def abrir(anexo, ate_em)
    pelo_link(anexo, ate_em) || pela_meta(anexo, ate_em) || nao_abriu(anexo)
  rescue StandardError => e
    Rails.logger.warn("[autonomia][story] nao_abriu account=#{anexo.account_id} attachment=#{anexo.id} motivo=#{e.class}")
    nao_abriu(anexo)
  end

  # Quantas imagens ainda cabem no turno. Nenhuma quando o agente não lê fotos.
  def vagas
    return 0 unless ::Autonomia::Agents::Config.operate_media_enabled?(@agent)

    [::Autonomia::Agents::Config::MAX_IMAGES_PER_MESSAGE - @fotos, 0].max
  end

  def nao_abriu(anexo)
    Visto.new(resposta: resposta_a_story?(anexo))
  end

  # -> o Visto, ou nil quando o link é de um vídeo ou não vale mais: aí o story da empresa é pedido à Meta. Rede fora do ar não
  # tem segunda tentativa.
  def pelo_link(anexo, ate_em)
    Visto.new(resposta: resposta_a_story?(anexo), foto: foto(anexo, anexo.external_url, ate_em))
  rescue StoryPeloLink::Falha => e
    nao_abriu(anexo) if e.passageira?
  end

  # -> o Visto, ou nil. O story de outra pessoa a Meta não entrega.
  def pela_meta(anexo, ate_em)
    midia = midia_na_meta(story_id(anexo), ate_em)
    url = ::Crm::MetaAds::ComentariosIa::Imagens.do_instagram(midia).first
    return if url.nil?

    Visto.new(resposta: resposta_a_story?(anexo), foto: foto(anexo, url, ate_em), capa: midia['media_type'] == 'VIDEO')
  rescue StoryPeloLink::Falha
    nil
  end

  # O leitor de fotos do turno: os mesmos formatos e o mesmo tamanho. nil: o modelo não vê esta foto.
  def foto(anexo, url, ate_em)
    story = StoryPeloLink.baixar!(anexo, url: url, prazo: ate_em - Time.current, videos: false)
    ::Autonomia::Agents::Operate::MessageMedia.new(agent: @agent, attachments: [story]).extract(videos: false).images.first
  ensure
    story&.fechar
  end

  # {} quando a Meta não respondeu ou recusou: os clientes registram o motivo, sem o token.
  def midia_na_meta(id, ate_em)
    prazo = [ate_em - Time.current, PRAZO_DA_META_S].min
    return {} if id.nil? || !prazo.positive?

    canal = @conversation.inbox.channel
    resposta = if canal.is_a?(Channel::FacebookPage)
                 relogio = Process.clock_gettime(Process::CLOCK_MONOTONIC) + prazo
                 ::Meta::AdsGraphClient.new(access_token: canal.page_access_token, prazo: relogio).object(id, fields: CAPA)
               else
                 ::Instagram::CommentsClient.new(canal, timeout: prazo).media(id)
               end
    resposta.ok ? resposta.data.to_h : {}
  end
end
