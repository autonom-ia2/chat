require 'rails_helper'

# #3567: o silêncio de cada lado sai antes da transcrição, e o tempo dos trechos volta ao tempo da gravação.
# Com o ffmpeg de verdade (a CI instala o mesmo pacote que a imagem de produção traz).
describe Waha::Ligacoes::SemSilencio do
  let(:pasta) { Dir.mktmpdir('sem-silencio') }

  # Estéreo de 30 s em MP3, como a gravação guardada: o cliente (esquerdo) fala de 0 a 3 s e de 20 a 23 s; o atendente
  # (direito) fica mudo, como na espera.
  let(:original) do
    File.join(pasta, 'ligacao.mp3').tap do |caminho|
      ffmpeg('-f', 'lavfi', '-i', 'sine=f=300:d=30', '-f', 'lavfi', '-i', 'sine=f=500:d=30', '-filter_complex',
             "[0]volume='between(t,0,3)+between(t,20,23)':eval=frame[l];[1]volume=0[r];[l][r]join=inputs=2:channel_layout=stereo[a]",
             '-map', '[a]', '-c:a', 'libmp3lame', caminho)
    end
  end

  after { FileUtils.remove_entry(pasta) }

  def ffmpeg(*argumentos)
    _saida, erro, status = Open3.capture3('ffmpeg', '-nostdin', '-loglevel', 'error', '-y', *argumentos)
    raise erro unless status.success?
  end

  def duracao(caminho)
    Open3.capture3('ffprobe', '-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', caminho).first.to_f
  end

  # Onde começa cada som no arquivo (o fim de cada silêncio).
  def inicios_do_som(caminho)
    log = Open3.capture3('ffmpeg', '-nostdin', '-hide_banner', '-nostats', '-i', caminho, '-af', 'silencedetect=n=-45dB:d=0.3',
                         '-f', 'null', '-')[1]
    log.lines.select { |linha| linha.include?('silence_end:') }.map { |linha| linha.split('silence_end:').last.to_f }
  end

  it 'tira o silêncio longo do lado com fala, deixa a folga nas pontas e devolve o tempo da gravação' do
    cliente = described_class.new(original, 'c0')
    cortado = File.join(pasta, 'cliente.ogg')
    cliente.gravar(cortado)

    expect(cliente).not_to be_mudo
    # 3 s de fala + 3 s de fala + a folga de meio segundo em cada ponta dos dois silêncios.
    expect(duracao(cortado)).to be_within(0.2).of(8)
    segunda_fala = inicios_do_som(cortado).first
    expect(segunda_fala).to be_within(0.2).of(4)
    expect(cliente.tempo(segunda_fala)).to be_within(0.2).of(20)
    expect(cliente.tempo(1.0)).to be_within(0.01).of(1.0)
  end

  it 'o lado sem som nenhum é mudo: nem vai para a transcrição' do
    expect(described_class.new(original, 'c1')).to be_mudo
  end

  it 'o lado que só diz um "sim" curto não é mudo' do
    sim = File.join(pasta, 'sim.mp3')
    ffmpeg('-f', 'lavfi', '-i', 'sine=f=300:d=30', '-af', "volume='between(t,10,10.3)':eval=frame", '-ac', '2', sim)

    expect(described_class.new(sim, 'c0')).not_to be_mudo
  end

  it 'sem silêncio longo, o lado vai inteiro' do
    falando = File.join(pasta, 'falando.mp3')
    ffmpeg('-f', 'lavfi', '-i', 'sine=f=300:d=10', '-ac', '2', falando)
    lado = described_class.new(falando, 'c0')
    cortado = File.join(pasta, 'lado.ogg')
    lado.gravar(cortado)

    expect(lado).not_to be_mudo
    expect(duracao(cortado)).to be_within(0.2).of(10)
    expect(lado.tempo(7.3)).to eq(7.3)
  end

  it 'o ffmpeg que não lê o arquivo vira "não deu"' do
    quebrado = File.join(pasta, 'quebrado.mp3').tap { |caminho| File.write(caminho, 'nao e audio') }

    expect { described_class.new(quebrado, 'c0') }.to raise_error(Waha::Ligacoes::Resumo::Parou)
  end
end
