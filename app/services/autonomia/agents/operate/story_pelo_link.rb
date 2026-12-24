# A MENÇÃO NUM STORY, LIDA PELO LINK (#4011). A Meta proíbe guardar a mídia do story, então o anexo tem só o link. Quem lê a foto
# ou a fala (o turno do agente, `Operate::MessageMedia`, e a IA do CRM, `Crm::Ai::LeitorDeMidia`) baixa na hora, para um arquivo
# temporário apagado no fim. Nada vai para o armazenamento.
#
# `abrir` troca cada menção sem arquivo por um anexo igual ao que havia antes, quando a cópia era guardada: `file_type` é `image` ou
# `video`, e `file.blob` é o arquivo temporário. O resto (id, meta, trava) é o do próprio anexo. Os outros anexos passam como vieram.
#
# O link vence quando o story sai do ar. `Falha#passageira?` separa a rede e a Meta fora do ar do story que não abre mais. O log leva
# o anexo e o motivo; nunca o link, que dá acesso à mídia.
class Autonomia::Agents::Operate::StoryPeloLink < SimpleDelegator
  TIPO = 'story_mention'.freeze
  # O prazo e o tamanho de uma menção em vídeo: o transcritor recusa acima disso. Um prazo só para todas as menções do turno.
  PRAZO_S = 20
  MAX_BYTES = Crm::Ai::Config::TRANSCRIPTION_BYTE_LIMIT
  STATUS_PASSAGEIROS = [408, 429].freeze

  class Falha < StandardError
    attr_reader :motivo

    def initialize(motivo, passageira:)
      @motivo = motivo
      @passageira = passageira
      super(motivo)
    end

    def passageira?
      @passageira
    end

    # A Meta recusou o link: o story venceu ou foi apagado.
    def fora_do_ar?
      motivo.start_with?('http_') && !passageira?
    end
  end

  # O que os leitores usam de um blob do ActiveStorage.
  Blob = Struct.new(:tempfile, :content_type) do
    def key
      @key ||= SecureRandom.hex(8)
    end

    def filename
      ActiveStorage::Filename.new("story.#{content_type.split('/').last}")
    end

    def byte_size
      tempfile.size
    end

    def checksum
      @checksum ||= Digest::MD5.file(tempfile.path).base64digest
    end

    def download
      File.binread(tempfile.path)
    end

    def open(&)
      File.open(tempfile.path, 'rb', &)
    end
  end
  Arquivo = Struct.new(:blob)

  def self.pelo_link?(attachment)
    attachment.file_type.to_s == TIPO && attachment.external_url.present? && !attachment.file.attached?
  end

  # O bloco recebe a lista com as menções abertas; a que não abriu sai dela. `videos: false`: só foto. Quem limita os downloads é o
  # prazo; quantas fotos e vídeos o modelo recebe, e o aviso do que passou, é com quem lê. fora_do_ar: recebe o id da menção cujo story
  # não existe mais.
  def self.abrir(attachments, videos: true, fora_do_ar: [])
    ate_em = PRAZO_S.seconds.from_now
    abertos = []
    lista = attachments.filter_map do |attachment|
      next attachment unless pelo_link?(attachment)

      ler(attachment, prazo: ate_em - Time.current, videos: videos, fora_do_ar: fora_do_ar)&.tap { |story| abertos << story }
    end
    yield lista
  ensure
    abertos&.each(&:fechar)
  end

  # Uma foto só, para a IA do CRM; o anexo com arquivo passa como veio. A menção que não abre mais, ou em vídeo, devolve nil. Rede ou
  # Meta fora do ar levanta o erro do arquivo que ainda não chegou, que o job da chegada tenta de novo.
  def self.abrir!(attachment)
    return yield(attachment) unless pelo_link?(attachment)

    story = baixar!(attachment, prazo: PRAZO_S, videos: false)
    yield story
  rescue Falha => e
    raise ActiveStorage::FileNotFoundError if e.passageira?

    nil
  ensure
    story&.fechar
  end

  # O vídeo já ouvido num turno anterior: a fala está no anexo, e o link pode ter vencido. O arquivo temporário leva a própria fala,
  # para o checksum ser o deste conteúdo; quem lê usa a fala guardada e não abre o arquivo.
  def self.com_fala_guardada(attachment)
    fala = attachment.meta.to_h['transcribed_text'].to_s
    new(attachment, copiar(StringIO.new(fala)), 'video/mp4') if fala.present?
  end
  private_class_method :com_fala_guardada

  def self.ler(attachment, prazo:, videos:, fora_do_ar:)
    (videos && com_fala_guardada(attachment)) || baixar!(attachment, prazo: prazo, videos: videos)
  rescue Falha => e
    fora_do_ar << attachment.id if e.fora_do_ar?
    nil
  rescue StandardError => e
    # Uma menção que falha de um jeito inesperado não leva junto os outros anexos do turno.
    Rails.logger.warn("[autonomia][story] nao_abriu attachment=#{attachment.id} motivo=#{e.class}")
    nil
  end
  private_class_method :ler

  # O arquivo de um story só, ou `Falha`. Quem chama fecha. `url`: outro endereço no lugar do link do anexo (a capa do vídeo, em
  # `StoryNoTurno`).
  def self.baixar!(attachment, prazo:, videos:, url: attachment.external_url)
    raise Falha.new('prazo', passageira: true) unless prazo.positive?

    SafeFetch.fetch(url, max_bytes: MAX_BYTES, total_timeout: prazo, max_retries: 0, schemes: %w[https],
                         allowed_content_type_prefixes: videos ? %w[image/ video/] : %w[image/]) do |baixado|
      new(attachment, copiar(baixado.tempfile), baixado.content_type)
    end
  rescue Falha, SafeFetch::Error => e
    falha = e.is_a?(Falha) ? e : falha_de(e)
    Rails.logger.warn("[autonomia][story] nao_abriu account=#{attachment.account_id} attachment=#{attachment.id} motivo=#{falha.motivo}")
    raise falha
  end

  def self.falha_de(erro)
    return Falha.new(erro.class.name.demodulize, passageira: erro.is_a?(SafeFetch::FetchError)) unless erro.is_a?(SafeFetch::HttpError)

    Falha.new("http_#{erro.status}", passageira: erro.status.to_i >= 500 || STATUS_PASSAGEIROS.include?(erro.status))
  end
  private_class_method :falha_de

  # O SafeFetch apaga o arquivo dele ao sair do bloco.
  def self.copiar(origem)
    copia = Tempfile.new('story', binmode: true)
    IO.copy_stream(origem, copia)
    copia.flush
    copia
  rescue StandardError
    copia&.close!
    raise
  end
  private_class_method :copiar

  attr_reader :file

  def initialize(attachment, tempfile, content_type)
    super(attachment)
    @tempfile = tempfile
    @content_type = content_type
    @file = Arquivo.new(Blob.new(tempfile, content_type))
  end

  def file_type
    @content_type.start_with?('video/') ? 'video' : 'image'
  end

  def fechar
    @tempfile.close!
  end
end
