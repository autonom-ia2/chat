require 'rails_helper'

# #3665 — a busca de uma página do site, de ponta a ponta com o SafeFetch: o site que manda https://x/sobre para
# http://x/sobre/ é lido no https do destino, uma vez, nunca em http e nunca em outro host.
RSpec.describe Autonomia::Agents::Knowledge::Processors::Site::Busca do
  let(:raiz) { 'https://93.184.216.34' }
  let(:busca) { described_class.new.tap { |busca| allow(busca).to receive(:esperar) } }
  let(:html) { { status: 200, body: '<p>Quem somos.</p>', headers: { 'Content-Type' => 'text/html' } } }

  it 'reads the https of a redirect to http on the same host, without asking in http' do
    stub_request(:get, "#{raiz}/sobre").to_return(status: 301, headers: { 'Location' => 'http://93.184.216.34/sobre/' })
    https = stub_request(:get, "#{raiz}/sobre/").to_return(html)
    http = stub_request(:get, 'http://93.184.216.34/sobre/')

    resposta = busca.pagina("#{raiz}/sobre")

    expect(resposta).to have_attributes(tipo: :pagina, url: "#{raiz}/sobre/")
    expect(resposta.corpo).to include('Quem somos.')
    expect(https).to have_been_requested.once
    expect(http).not_to have_been_requested
  end

  it 'does not follow a redirect to another host, and says why' do
    stub_request(:get, "#{raiz}/sobre").to_return(status: 301, headers: { 'Location' => 'https://outro.com.br/sobre' })
    fora = stub_request(:get, 'https://outro.com.br/sobre')

    expect(busca.pagina("#{raiz}/sobre")).to have_attributes(tipo: :ignorar, motivo: 'redireciona')
    expect(fora).not_to have_been_requested
  end

  it 'stops after one try when the https of the destination redirects to http again' do
    stub_request(:get, "#{raiz}/sobre").to_return(status: 301, headers: { 'Location' => 'http://93.184.216.34/sobre/' })
    de_novo = stub_request(:get, "#{raiz}/sobre/").to_return(status: 301, headers: { 'Location' => 'http://93.184.216.34/sobre/' })

    expect(busca.pagina("#{raiz}/sobre")).to have_attributes(tipo: :ignorar, motivo: 'redireciona')
    expect(de_novo).to have_been_requested.once
  end

  it 'says the address does not exist on a 404' do
    stub_request(:get, "#{raiz}/velha").to_return(status: 404)

    expect(busca.pagina("#{raiz}/velha")).to have_attributes(tipo: :ignorar, motivo: 'nao_existe')
  end
end
