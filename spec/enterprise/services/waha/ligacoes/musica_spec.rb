require 'rails_helper'

# #3512: a música de espera própria da caixa só vale depois que o motor a aceita.
describe Waha::Ligacoes::Musica do
  let(:channel) do
    create(:channel_api, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true })
  end
  let(:inbox) { channel.inbox }
  let(:client) { instance_double(Waha::Client, c2y_calls_music_put: { 'source' => 'custom' }, c2y_calls_music_delete: {}) }
  let(:motor) { instance_double(Waha::Ligacoes::Motor, client: client, sessao: 's1') }
  let(:musica) { described_class.new(inbox, motor: motor) }

  around { |example| with_modified_env(FRONTEND_URL: 'https://painel.example') { example.run } }

  # WAV PCM 16 bits: `segundos` de silêncio, com `canais` e `taxa`.
  def wav(segundos, canais: 1, taxa: 16_000)
    dados = "\0".b * (taxa * 2 * canais * segundos)
    fmt = [1, canais, taxa, taxa * 2 * canais, 2 * canais, 16].pack('vvVVvv')
    corpo = "WAVE#{['fmt ', fmt.bytesize].pack('a4V')}#{fmt}#{['data', dados.bytesize].pack('a4V')}#{dados}"
    arquivo = Tempfile.new(['musica', '.wav'])
    arquivo.binmode
    arquivo.write("RIFF#{[corpo.bytesize].pack('V')}#{corpo}")
    arquivo.flush
    arquivo
  end

  it 'lê a duração do WAV 16 kHz mono e recusa outro formato' do
    expect(musica.conferir!(wav(3).path)).to eq(3)
    expect { musica.conferir!(wav(1, canais: 2).path) }.to raise_error(described_class::Invalida, 'formato')
    expect { musica.conferir!(wav(1, taxa: 44_100).path) }.to raise_error(described_class::Invalida, 'formato')

    texto = Tempfile.new('nao-e-wav')
    texto.write('ID3 não é wav')
    texto.flush
    expect { musica.conferir!(texto.path) }.to raise_error(described_class::Invalida, 'formato')
  end

  it 'recusa a música com mais de 10 min sem chamar o motor' do
    stub_const("#{described_class}::MAXIMO", 2)

    expect { musica.trocar!(wav(3), 'longa.wav') }.to raise_error(described_class::Invalida, 'longa')
    expect(client).not_to have_received(:c2y_calls_music_put)
  end

  it 'envia ao motor o link e o sha256, e só então a música vira a da caixa' do
    arquivo = wav(2)

    musica.trocar!(arquivo, 'minha.wav')

    expect(client).to have_received(:c2y_calls_music_put)
      .with(session: 's1', url: be_present, sha256: Digest::SHA256.file(arquivo.path).hexdigest)
    expect(inbox.reload.musica_de_espera).to be_attached
    expect(musica.dados).to include(propria: true, nome: 'minha.wav', duracao_segundos: 2)
  end

  # #3775: a padrão também tem o que ouvir, e o arquivo existe onde o endereço aponta.
  it 'sem a própria, o endereço para ouvir é o da música padrão' do
    expect(musica.dados).to include(propria: false, ouvir_url: described_class::OUVIR_PADRAO)
    expect(Rails.public_path.join(described_class::OUVIR_PADRAO.delete_prefix('/'))).to be_file
  end

  it 'motor recusou: a música da caixa não muda' do
    allow(client).to receive(:c2y_calls_music_put).and_raise(Waha::Client::Error.new('sha_mismatch', status: 422))

    expect { musica.trocar!(wav(2), 'minha.wav') }.to raise_error(described_class::Recusada)
    expect(inbox.reload.musica_de_espera).not_to be_attached
  end

  it 'voltar para a padrão apaga no motor e na caixa' do
    musica.trocar!(wav(1), 'minha.wav')

    musica.voltar_para_padrao!

    expect(client).to have_received(:c2y_calls_music_delete).with(session: 's1')
  end

  it 'o reenvio depois do fallback sai uma vez por janela' do
    musica.trocar!(wav(1), 'minha.wav')
    Redis::Alfred.delete("waha:ligacao:musica:#{inbox.id}")

    expect { 2.times { described_class.new(inbox.reload, motor: motor).reenviar_depois } }
      .to have_enqueued_job(Waha::Ligacoes::MusicaJob).with(inbox.id).once
  end
end
