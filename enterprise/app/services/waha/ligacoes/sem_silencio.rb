# Um lado da ligação gravada (um canal do arquivo estéreo) sem os silêncios longos, antes da transcrição (#3567).
#
# O whisper-1 inventa texto onde não há fala: no silêncio ele repete a última coisa que ouviu ("33, 33, 33…") e, preso
# na repetição, perde a fala que vem depois. Na espera (etapa 6) o canal do atendente fica em silêncio por minutos.
# Então o silêncio de MINIMO segundos ou mais sai do áudio antes de ir para a IA (fica FOLGA de cada ponta, para a fala
# não começar nem terminar cortada), e `tempo` leva o tempo de cada trecho que a IA devolve de volta ao tempo da
# gravação, para os dois lados continuarem em ordem. O lado sem som nenhum nem vai para a IA. A conta paga só os
# segundos com som.
#
# O silêncio é medido pelo `silencedetect` do ffmpeg: volume, não conteúdo. O corte junta os pedaços com som lidos
# direto do arquivo (`-ss`/`-to` + `concat`): o `aselect` do ffmpeg 8.0, o da imagem de produção, não descarta nada.
class Waha::Ligacoes::SemSilencio
  LIMIAR = '-45dB'.freeze
  MINIMO = 2
  FOLGA = 0.5
  # Menos som que isso no lado inteiro é estalo, não palavra (um "sim" curto tem uns 0,3 s).
  SOM = 0.1
  OPUS = ['-c:a', 'libopus', '-b:a', '24k'].freeze

  def initialize(original, canal, call_id = nil)
    @original = original
    @canal = canal
    @call_id = call_id
    @duracao, @silencios = detectar
  end

  # Sem som no lado inteiro (o atendente na espera): não tem fala.
  def mudo?
    @duracao.present? && @duracao - @silencios.sum { |inicio, fim| fim - inicio } < SOM
  end

  # Grava em `destino` este canal, mono e sem os silêncios longos.
  def gravar(destino)
    return ffmpeg('-loglevel', 'error', '-i', @original, '-af', mono, *OPUS, destino) if cortes.empty?

    entradas = com_som.flat_map { |inicio, fim| ['-ss', segundos(inicio), *(['-to', segundos(fim)] if fim), '-i', @original] }
    juntar = "#{Array.new(com_som.size) { |indice| "[#{indice}:a]" }.join}concat=n=#{com_som.size}:v=0:a=1,#{mono}[lado]"
    ffmpeg('-loglevel', 'error', *entradas, '-filter_complex', juntar, '-map', '[lado]', *OPUS, destino)
  end

  # O ponto da gravação que corresponde a um ponto do áudio cortado.
  def tempo(cortado)
    cortes.reduce(cortado) { |tempo, (inicio, fim)| tempo >= inicio ? tempo + (fim - inicio) : tempo }
  end

  # O segundo da gravação (com fração) em que começa um trecho que a IA devolveu para este lado: o da primeira palavra
  # dele (`words`, o tempo de cada palavra), porque o começo do trecho do whisper-1 vem em 0 mesmo com silêncio antes e as
  # falas dos dois lados empatavam em "0:00". Se ainda cair num silêncio medido (a folga do corte), vai para o fim dele.
  def inicio(trecho, palavras)
    ponto = tempo(primeira_palavra(trecho, palavras))
    silencio = @silencios.find { |de, ate| (de...ate).cover?(ponto) }
    silencio ? silencio.last : ponto
  end

  private

  # O começo da primeira palavra que cai dentro do trecho; sem o tempo das palavras, o do próprio trecho.
  def primeira_palavra(trecho, palavras)
    dentro = trecho['start'].to_f...(trecho['end'] || Float::INFINITY).to_f
    palavra = Array(palavras).find { |item| dentro.cover?(item['start'].to_f) }
    (palavra || trecho)['start'].to_f
  end

  def mono
    "pan=mono|c0=#{@canal}"
  end

  def cortes
    @cortes ||= @silencios.map { |inicio, fim| [inicio + FOLGA, fim - FOLGA] }
  end

  # O que fica: da gravação, os pedaços entre os cortes (o último vai até o fim do arquivo).
  def com_som
    @com_som ||= [0, *cortes.flatten, nil].each_slice(2).to_a
  end

  def segundos(valor)
    format('%.3f', valor)
  end

  def detectar
    log = ffmpeg('-hide_banner', '-nostats', '-loglevel', 'info', '-i', @original,
                 '-af', "#{mono},silencedetect=n=#{LIMIAR}:d=#{MINIMO}", '-f', 'null', '-')
    linhas = log.to_s.lines
    duracao = duracao_de(linhas)
    [duracao, silencios_de(linhas, duracao)]
  end

  # "silence_start: 3.01" abre um silêncio e "silence_end: 20.00 | silence_duration: 16.99" fecha o último aberto, linha a
  # linha. O que ficou aberto vai até o fim do arquivo (o ffmpeg mais antigo não fecha o último); sem a duração, fica de
  # fora (o lado vai inteiro).
  def silencios_de(linhas, duracao)
    silencios = linhas.each_with_object([]) { |linha, lista| anotar(lista, linha) }
    silencios.filter_map { |inicio, fim| fechado(inicio, fim || duracao) }
  end

  def anotar(silencios, linha)
    silencios << [marca(linha, 'silence_start:'), nil] if linha.include?('silence_start:')
    silencios.last[1] = marca(linha, 'silence_end:') if linha.include?('silence_end:') && silencios.any?
  end

  def fechado(inicio, fim)
    [inicio, fim] if fim
  end

  # Os segundos depois do rótulo ("silence_end: 20.00 | silence_duration: …" dá 20.0).
  def marca(linha, rotulo)
    linha.split(rotulo).last.split('|').first.to_f
  end

  # "Duration: 00:02:28.12, start: ..." em segundos; nil quando o arquivo não diz ("N/A"): aí o lado nunca é mudo.
  def duracao_de(linhas)
    linha = linhas.find { |item| item.include?('Duration:') }
    horas, minutos, segundos = linha.to_s.split('Duration:').last.to_s.split(',').first.to_s.strip.split(':')
    return if segundos.nil?

    (horas.to_i * 3600) + (minutos.to_i * 60) + segundos.to_f
  end

  # O stderr do ffmpeg (onde ele escreve o que achou); falhou, a ligação fica "não deu", com o motivo no log.
  def ffmpeg(*argumentos)
    _saida, erro, status = Open3.capture3('ffmpeg', '-nostdin', '-y', *argumentos)
    return erro if status.success?

    Rails.logger.warn("[waha][resumo] ffmpeg call=#{@call_id} canal=#{@canal}: #{erro.to_s.lines.last}")
    raise Waha::Ligacoes::Resumo::Parou, 'nao_deu'
  end
end
