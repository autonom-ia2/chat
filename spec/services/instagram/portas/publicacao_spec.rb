require 'rails_helper'

# Pôr as perguntas no Instagram (#4012): nunca sem ler antes, e o que era do dono fica guardado como veio.
RSpec.describe Instagram::Portas::Publicacao do
  let(:account) { create(:account) }
  let(:inbox) { create(:channel_instagram, account: account).inbox }
  let(:cliente) { instance_double(Instagram::PerguntasClient) }
  let(:do_dono) do
    [{ 'locale' => 'default', 'call_to_actions' => [{ 'question' => 'Onde fica a loja?', 'payload' => 'LOJA' }] },
     { 'locale' => 'en_US', 'call_to_actions' => [{ 'question' => 'Where is it?', 'payload' => 'LOJA' }] }]
  end
  let(:nossas) { Instagram::Portas::Grupos.de(['Tem vaga?']) }
  let(:escritor) { instance_double(Instagram::Portas::EscreverPerguntas, call: ['Vaga?']) }
  let(:deu) { resultado(data: { 'success' => true }) }

  before do
    allow(Instagram::PerguntasClient).to receive(:new).and_return(cliente)
    allow(Instagram::Portas::EscreverPerguntas).to receive(:new).and_return(escritor)
    allow(cliente).to receive(:publicar).and_return(deu)
    no_instagram([])
  end

  def resultado(sucesso: true, data: nil, code: nil, http: 200)
    Meta::AdsGraphClient::Result.new(ok: sucesso, http_code: http, data: data, error_code: code)
  end

  def no_instagram(grupos)
    allow(cliente).to receive(:ler).and_return(resultado(data: { 'data' => grupos }))
  end

  def porta(**campos)
    @porta ||= create(:instagram_porta, account: account, inbox: inbox, estado: 'publicando', perguntas: ['Tem vaga?'], **campos)
  end

  it 'publica o que o dono mandou e guarda a cópia crua do que havia', :aggregate_failures do
    no_instagram(do_dono)

    expect(described_class.new(porta).call).to be(true)
    expect(cliente).to have_received(:publicar).with(nossas)
    expect(porta.reload).to have_attributes(estado: 'publicada', antes: do_dono, tentativas: 0)
    expect(porta.publicada_em).to be_present
  end

  it 'sem conseguir ler, não publica e pede outra tentativa', :aggregate_failures do
    allow(cliente).to receive(:ler).and_return(resultado(sucesso: false, http: 500))

    expect(described_class.new(porta).call).to be(false)
    expect(cliente).not_to have_received(:publicar)
    expect(porta.reload).to have_attributes(estado: 'falhou', erro_codigo: 'leitura')
  end

  it 'uma mudança nossa por cima de outra nossa não apaga a cópia do dono' do
    porta(antes: do_dono)
    no_instagram(Instagram::Portas::Grupos.de(['Quanto custa?']))
    described_class.new(porta).call

    expect(porta.reload.antes).to eq(do_dono)
  end

  it 'voltar para as de antes manda a cópia como veio e troca os conjuntos', :aggregate_failures do
    porta(antes: do_dono, perguntas: ['Onde fica a loja?'])
    no_instagram(nossas)
    described_class.new(porta).call

    expect(cliente).to have_received(:publicar).with(do_dono)
    expect(porta.reload).to have_attributes(estado: 'publicada', antes: nossas)
  end

  it 'na volta, o que mudou no Instagram nesse meio-tempo fica guardado antes de sair', :aggregate_failures do
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    porta(antes: do_dono, perguntas: ['Onde fica a loja?'])
    trocadas = [{ 'locale' => 'default', 'call_to_actions' => [{ 'question' => 'Abre no feriado?', 'payload' => 'OUTRO' }] }]
    no_instagram(trocadas)
    allow(cliente).to receive(:publicar) do |grupos|
      expect(grupos).to eq(do_dono)
      expect(Rails.cache.read("instagram_portas:sai:#{porta.id}")).to eq(trocadas)
      deu
    end

    expect(described_class.new(porta).call).to be(true)
    expect(porta.reload).to have_attributes(estado: 'publicada', antes: trocadas)
  end

  it 'na volta, sem conseguir ler, não publica', :aggregate_failures do
    porta(antes: do_dono, perguntas: ['Onde fica a loja?'])
    allow(cliente).to receive(:ler).and_return(resultado(sucesso: false, http: 500))

    expect(described_class.new(porta).call).to be(false)
    expect(cliente).not_to have_received(:publicar)
    expect(porta.reload).to have_attributes(estado: 'falhou', antes: do_dono)
  end

  it 'a volta que a Meta aplicou sem a resposta chegar não perde o conjunto que saiu', :aggregate_failures do
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    porta(antes: do_dono, perguntas: ['Onde fica a loja?'])
    no_instagram(nossas)
    allow(cliente).to receive(:publicar).and_return(resultado(sucesso: false, http: nil), deu)
    expect(described_class.new(porta).call).to be(false)

    no_instagram(do_dono)
    expect(described_class.new(porta.reload).call).to be(true)
    expect(porta.reload).to have_attributes(estado: 'publicada', antes: nossas)
    expect(cliente).to have_received(:publicar).once
  end

  it 'a publicação que a Meta aplicou sem a resposta chegar não vai de novo', :aggregate_failures do
    no_instagram(do_dono)
    allow(cliente).to receive(:publicar).and_return(resultado(sucesso: false, http: nil))
    expect(described_class.new(porta).call).to be(false)

    no_instagram(nossas)
    expect(described_class.new(porta.reload).call).to be(true)
    expect(porta.reload).to have_attributes(estado: 'publicada', antes: do_dono)
    expect(cliente).to have_received(:publicar).once
  end

  it 'o Instagram não respondeu: falhou, e a cópia não troca antes da hora', :aggregate_failures do
    porta(antes: do_dono, perguntas: ['Onde fica a loja?'])
    no_instagram(nossas)
    allow(cliente).to receive(:publicar).and_return(resultado(sucesso: false, http: 503))

    expect(described_class.new(porta).call).to be(false)
    expect(porta.reload).to have_attributes(estado: 'falhou', antes: do_dono)
  end

  it 'o Instagram recusou: a IA escreve mais curtas e a contagem sobe', :aggregate_failures do
    allow(cliente).to receive(:publicar).and_return(resultado(sucesso: false, http: 400, code: 100))

    expect(described_class.new(porta).call).to be(true)
    expect(escritor).to have_received(:call).with(encurtar: ['Tem vaga?'])
    expect(porta.reload).to have_attributes(estado: 'recusada', erro_codigo: '100', tentativas: 1, sugestao: ['Vaga?'], perguntas: ['Tem vaga?'])
  end

  it 'com o login caído, espera entrarem de novo sem chamar a Meta', :aggregate_failures do
    inbox.channel.prompt_reauthorization!

    expect(described_class.new(porta).call).to be(true)
    expect(cliente).not_to have_received(:ler)
    expect(porta.reload).to have_attributes(estado: 'falhou', erro_codigo: 'login')
  end

  it 'o dono mudou enquanto o Instagram respondia: vale a lista nova' do
    allow(cliente).to receive(:publicar) do
      Instagram::Porta.find(porta.id).update!(perguntas: ['Outra?'])
      deu
    end
    described_class.new(porta).call

    expect(porta.reload).to have_attributes(estado: 'publicando', perguntas: ['Outra?'])
  end

  it 'o que já saiu da fila não é publicado' do
    described_class.new(porta(estado: 'retirada')).call

    expect(cliente).not_to have_received(:publicar)
  end
end
