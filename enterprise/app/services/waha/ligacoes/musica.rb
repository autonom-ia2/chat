# A música de espera da caixa WAHA (#3512). Toda caixa já tem a padrão, que vem dentro do motor; quem gerencia a caixa
# pode trocar por uma própria na aba Ligações. Contrato: comentário da #3512, seção 4.
#
# - O navegador converte o arquivo para WAV PCM 16 bits, mono, 16 kHz (até 10 min) antes de enviar. Aqui a conferência
#   se repete pelo cabeçalho do WAV: formato errado ou longo demais não muda nada para o cliente.
# - O motor baixa a música por um link assinado de 10 min e confere o sha256. Só depois do 200 dele a música vira a
#   da caixa (anexo `musica_de_espera`); com erro, a anterior continua.
# - O motor que perdeu a música própria toca a padrão e avisa (`music: "fallback"` no call.status): o painel envia de
#   novo sozinho (`reenviar_depois`), no máximo uma vez a cada REENVIO.
class Waha::Ligacoes::Musica
  ANEXO = :musica_de_espera
  TAXA = 16_000
  BYTES_POR_SEGUNDO = TAXA * 2
  MAXIMO = 10.minutes.to_i
  # O áudio de 10 min mais um cabeçalho folgado.
  MAXIMO_BYTES = (BYTES_POR_SEGUNDO * MAXIMO) + 4096
  VALIDADE_DO_LINK = 10.minutes
  REENVIO = 10.minutes
  # A padrão para ouvir na aba (#3775). O motor gera a dele no código (waha-c2y, c2ycalls/music.go, defaultHoldLoop):
  # este MP3 é o mesmo laço de 16 s, feito com a mesma receita. Mudou a receita no motor, gere o arquivo de novo.
  OUVIR_PADRAO = '/audio/dashboard/musica-de-espera-padrao.mp3'.freeze

  # O arquivo não é o WAV que o navegador prepara (`formato`) ou passa de 10 min (`longa`).
  Invalida = Class.new(StandardError)
  # O motor não aceitou ou não respondeu: a música da caixa não mudou.
  Recusada = Class.new(StandardError)

  def initialize(inbox, motor: nil)
    @inbox = inbox
    @motor = motor || Waha::Ligacoes::Motor.new(inbox)
  end

  # O motor da caixa sabe pôr em espera (anuncia "hold"): só então a música aparece na aba.
  def disponivel?
    Waha::EngineCapabilities.hold_calls?(Waha::Ligacoes::Caixa.motor(@inbox))
  end

  def dados
    propria = anexo.attached?
    {
      disponivel: disponivel?, propria: propria,
      nome: propria ? anexo.filename.to_s : nil,
      duracao_segundos: propria ? anexo.blob.metadata['duracao'] : nil,
      ouvir_url: propria ? Rails.application.routes.url_helpers.rails_blob_path(anexo, only_path: true) : OUVIR_PADRAO
    }
  end

  # `arquivo`: o upload do navegador (já em WAV 16 kHz mono).
  def trocar!(arquivo, nome)
    duracao = conferir!(arquivo.path)
    blob = ActiveStorage::Blob.create_and_upload!(
      io: File.open(arquivo.path, 'rb'), filename: nome.presence || 'musica.wav', content_type: 'audio/wav',
      metadata: { 'duracao' => duracao, 'sha256' => Digest::SHA256.file(arquivo.path).hexdigest }
    )
    begin
      enviar!(blob)
    rescue Recusada
      blob.purge_later
      raise
    end
    @inbox.public_send(ANEXO).attach(blob)
  end

  # Volta para a padrão: o motor esquece a própria e o anexo some.
  def voltar_para_padrao!
    @motor.client.c2y_calls_music_delete(session: @motor.sessao)
    anexo.purge_later if anexo.attached?
  rescue Waha::Client::Error => e
    Rails.logger.warn("[waha calls] música da caixa #{@inbox.id}: o motor não voltou para a padrão (#{e.class} #{e.status})")
    raise Recusada, 'engine refused'
  end

  # O motor tocou a padrão no lugar da própria: envia de novo, fora do evento.
  def reenviar_depois
    return unless anexo.attached?
    return unless ::Redis::Alfred.set("waha:ligacao:musica:#{@inbox.id}", 1, nx: true, ex: REENVIO.to_i)

    Waha::Ligacoes::MusicaJob.perform_later(@inbox.id)
  end

  def reenviar!
    return unless anexo.attached?

    enviar!(anexo.blob)
  rescue Recusada
    nil
  end

  # A duração (s) do WAV 16 kHz mono de 16 bits, ou Invalida.
  def conferir!(caminho)
    raise Invalida, 'longa' if File.size(caminho) > MAXIMO_BYTES

    duracao = File.open(caminho, 'rb') { |io| Waha::Ligacoes::Musica.duracao_do_wav(io) }
    raise Invalida, 'formato' if duracao.nil? || duracao <= 0
    raise Invalida, 'longa' if duracao > MAXIMO

    duracao
  end

  # Lê os blocos do RIFF: "fmt " (PCM, 1 canal, 16 kHz, 16 bits) e "data". nil se não for esse WAV.
  def self.duracao_do_wav(io)
    return unless riff_wave?(io)

    formato_ok = false
    each_bloco(io) do |nome, tamanho|
      return (formato_ok ? (tamanho.to_f / BYTES_POR_SEGUNDO).round : nil) if nome == 'data'

      corpo = io.read(tamanho + (tamanho % 2)).to_s
      formato_ok = formato_pcm?(corpo) if nome == 'fmt '
    end
    nil
  end

  def self.riff_wave?(io)
    io.read(4) == 'RIFF' && io.read(4)&.bytesize == 4 && io.read(4) == 'WAVE'
  end

  # Cada bloco do RIFF: o nome (4 letras) e o tamanho do corpo, que quem chama lê ou pula.
  def self.each_bloco(io)
    while (cabecalho = io.read(8)) && cabecalho.bytesize == 8
      yield cabecalho.byteslice(0, 4), cabecalho.byteslice(4, 4).unpack1('V')
    end
  end

  def self.formato_pcm?(corpo)
    return false if corpo.bytesize < 16

    tipo, canais, taxa, _por_segundo, _bloco, bits = corpo.unpack('vvVVvv')
    tipo == 1 && canais == 1 && taxa == TAXA && bits == 16
  end

  private

  def anexo
    @inbox.public_send(ANEXO)
  end

  def enviar!(blob)
    @motor.client.c2y_calls_music_put(session: @motor.sessao, url: link(blob), sha256: sha256_de(blob))
  rescue Waha::Client::Error => e
    Rails.logger.warn("[waha calls] música da caixa #{@inbox.id}: o motor não aceitou (#{e.class} #{e.status})")
    raise Recusada, 'engine refused'
  end

  def sha256_de(blob)
    blob.metadata['sha256'].presence || blob.open { |arquivo| Digest::SHA256.file(arquivo.path).hexdigest }
  end

  # Endereço direto do armazenamento (no S3, assinado e com prazo), que o motor lê sem login.
  def link(blob)
    ActiveStorage::Current.set(url_options: { host: ENV.fetch('FRONTEND_URL', '') }) do
      blob.url(expires_in: VALIDADE_DO_LINK)
    end
  end
end
