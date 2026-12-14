# As falas da ligação gravada, dos dois lados, na ordem em que foram ditas (#3508), para o resumo (`Resumo`).
#
# O áudio é estéreo (cliente no canal esquerdo, atendente no direito): o ffmpeg separa os dois lados e cada um é
# transcrito à parte, com o tempo de cada trecho. Assim "quem falou o quê" sai do canal, sem adivinhar. O silêncio longo
# de cada lado sai antes da IA (`SemSilencio`, #3567), e o trecho que o próprio retorno marca como pouco confiável fica
# de fora (`confiavel?`): no silêncio e na fala monótona o modelo inventa repetição. O tempo de cada fala é o da primeira
# palavra dela, levado ao tempo da gravação (`SemSilencio#inicio`, #3805).
class Waha::Ligacoes::Transcricao
  # O canal de cada lado no arquivo do motor (contrato c2y-calls-1: esquerdo = cliente, direito = atendente).
  LADOS = { 'cliente' => 'c0', 'atendente' => 'c1' }.freeze
  # Os limites do próprio Whisper (openai/whisper, `transcribe`: no_speech_threshold, compression_ratio_threshold e
  # logprob_threshold). Trecho que o modelo acha que é silêncio (o canal de quem não falou inventa frase do nada); texto
  # que comprime demais, porque se repete ("33, 33, 33…"); e trecho em que o modelo mesmo não confia.
  SILENCIO = 0.6
  REPETICAO = 2.4
  INCERTEZA = -1.0

  def initialize(call)
    @call = call
  end

  # As falas `{ 't', 'lado', 'texto' }` na ordem em que foram ditas. A ordem sai do tempo com fração, e cada fala guarda
  # o segundo inteiro; no empate, o atendente vem antes, sempre do mesmo jeito.
  def falas(credencial)
    cliente = Crm::Ai::TranscriptionClient.new(credential: credencial)
    com_os_lados do |lados|
      falas = lados.flat_map { |lado, (caminho, audio)| caminho ? falas_do_lado(cliente, lado, caminho, audio) : [] }
      ordenadas = falas.sort_by { |fala| [fala['t'], fala['lado']] }
      ordenadas.each { |fala| fala['t'] = fala['t'].floor }
    end
  end

  private

  def falas_do_lado(cliente, lado, caminho, audio)
    resposta = cliente.transcribe_segments(caminho)
    trechos = Array(resposta['segments'])
    confiaveis = trechos.select { |trecho| confiavel?(trecho) }
    Rails.logger.info("[waha][resumo] call=#{@call.id} lado=#{lado} trechos=#{trechos.size} descartados=#{trechos.size - confiaveis.size}")
    confiaveis.map do |trecho|
      { 't' => audio.inicio(trecho, resposta['words']), 'lado' => lado, 'texto' => trecho['text'].to_s.strip }
    end
  end

  def confiavel?(trecho)
    trecho['text'].to_s.strip.present? && trecho['no_speech_prob'].to_f <= SILENCIO &&
      trecho['compression_ratio'].to_f <= REPETICAO && trecho['avg_logprob'].to_f >= INCERTEZA
  end

  # Os dois lados da gravação em arquivos separados (mono, sem o silêncio longo), apagados no fim. O lado mudo fica sem
  # arquivo: não vai para a IA.
  def com_os_lados
    Dir.mktmpdir('ligacao') do |pasta|
      original = File.join(pasta, "ligacao#{arquivo.filename.extension_with_delimiter}")
      File.binwrite(original, arquivo.download)
      yield(LADOS.to_h { |lado, canal| [lado, separar(original, canal, File.join(pasta, "#{lado}.ogg"))] })
    end
  end

  def separar(original, canal, destino)
    audio = Waha::Ligacoes::SemSilencio.new(original, canal, @call.id)
    return [nil, audio] if audio.mudo?

    audio.gravar(destino)
    [destino, audio]
  end

  def arquivo
    anexo = @call.message&.attachments&.find(&:audio?)
    gravado = anexo ? anexo.file : @call.recording
    raise Waha::Ligacoes::Resumo::Parou, 'nao_deu' unless gravado.attached?

    gravado
  end
end
