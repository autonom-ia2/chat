require 'rails_helper'

describe Widget::ConferirSiteJob do
  let(:canal) { create(:channel_widget, website_url: 'https://loja.example.com') }
  let(:conferencia) { Widget::ConferenciaDoSite.new(canal) }
  let(:pagina) { instance_double(Widget::PaginaDoSite, conferir: 'codigo_na_pagina') }

  before { allow(Widget::PaginaDoSite).to receive(:new).and_return(pagina) }

  def pedir
    conferencia.pedir
    ActiveJob::Base.queue_adapter.enqueued_jobs.last['arguments'].last
  end

  def estado
    Widget::ConferenciaDoSite.new(Channel::WebWidget.find(canal.id)).estado
  end

  it 'guarda cada resultado para a tela, por pouco tempo' do
    %w[codigo_na_pagina codigo_de_outro_canal nao_achamos nao_abriu].each_with_index do |resultado, indice|
      canal.update!(website_url: "https://loja#{indice}.example.com")
      allow(pagina).to receive(:conferir).and_return(resultado)

      described_class.perform_now(canal.id, pedir)

      expect(estado).to eq(resultado)
    end
    chaves = []
    Redis::Alfred.scan_each(match: "WIDGET::CONFERENCIA_DO_SITE::#{canal.id}::*") { |chave| chaves << chave }
    expect(chaves.size).to eq(4)
    expect(chaves.map { |chave| Redis::Alfred.ttl(chave) }).to all(be_between(1, 30))
  end

  it 'o endereço trocado durante a leitura não recebe o resultado do antigo' do
    pedido = pedir
    allow(pagina).to receive(:conferir) do
      Channel::WebWidget.find(canal.id).update!(website_url: 'https://outra.example.com')
      'codigo_na_pagina'
    end

    described_class.perform_now(canal.id, pedido)

    expect(estado).to eq('sem_conferencia')
  end

  it 'o endereço trocado antes da leitura, o pedido vencido e o canal apagado não abrem página nenhuma' do
    pedido = pedir
    canal.update!(website_url: 'https://outra.example.com')
    described_class.perform_now(canal.id, pedido)
    described_class.perform_now(canal.id, 'pedido-de-outra-hora')
    described_class.perform_now(0, pedido)

    expect(pagina).not_to have_received(:conferir)
  end

  it 'com um defeito na leitura, solta o pedido na hora e deixa o erro subir' do
    pedido = pedir
    allow(pagina).to receive(:conferir).and_raise(NoMethodError)

    expect { described_class.perform_now(canal.id, pedido) }.to raise_error(NoMethodError)
    expect(estado).to eq('sem_conferencia')
  end
end
