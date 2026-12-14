require 'rails_helper'

describe Widget::VistoNoSiteService do
  let(:web_widget) { create(:channel_widget) }

  def registrar(referer: 'https://loja.example.com/produtos?cliente=ana', botao: 'channel')
    described_class.new(web_widget: web_widget, pagina: referer, botao: botao).perform
    web_widget.reload
  end

  before do
    Redis::Alfred.scan_each(match: "WIDGET::VISTO_NO_SITE::#{web_widget.id}::*") { |chave| Redis::Alfred.delete(chave) }
  end

  it 'guarda só a origem da página, a hora e o botão do código' do
    freeze_time do
      registrar(botao: 'code')

      expect(web_widget.site_last_seen_origin).to eq('https://loja.example.com')
      expect(web_widget.site_last_seen_at).to eq(Time.current)
      expect(web_widget.site_bubble_in_code).to be(true)
    end
  end

  it 'avisa o painel para buscar a lista de canais de novo' do
    conta = web_widget.account
    allow(conta).to receive(:update_cache_key)
    registrar
    expect(conta).to have_received(:update_cache_key).with('inbox')
  end

  it 'mantém a porta que não é a padrão' do
    registrar(referer: 'http://loja.example.com:8080/')

    expect(web_widget.site_last_seen_origin).to eq('http://loja.example.com:8080')
  end

  it 'grava no máximo uma vez a cada intervalo pela mesma origem e o mesmo código' do
    registrar
    primeira = web_widget.site_last_seen_at

    travel 1.minute do
      registrar
      expect(web_widget.site_last_seen_at).to eq(primeira)
    end
  end

  it 'troca o botão na hora quando o código do site muda' do
    registrar(botao: 'code')
    registrar(botao: 'channel')

    expect(web_widget.site_bubble_in_code).to be(false)
  end

  it 'sem o parâmetro do SDK, grava a visita e deixa o botão como estava' do
    registrar(botao: 'code')
    registrar(referer: 'https://outra.example.com/', botao: nil)

    expect(web_widget.site_last_seen_origin).to eq('https://outra.example.com')
    expect(web_widget.site_bubble_in_code).to be(true)
  end

  it 'ignora endereço vazio, inválido ou que não é de página web' do
    ['', nil, 'nao é url', 'file:///index.html', 'javascript:alert(1)'].each { |referer| registrar(referer: referer) }

    expect(web_widget.site_last_seen_at).to be_nil
  end

  it 'ignora a central de ajuda da plataforma, que carrega o chat sem o botão no código' do
    create(:portal, account: web_widget.account, custom_domain: 'ajuda.example.com')
    registrar(referer: 'https://ajuda.example.com/hc/artigos')

    with_modified_env FRONTEND_URL: 'https://app.example.com' do
      registrar(referer: 'https://app.example.com/hc/x/pt_BR')
    end

    expect(web_widget.site_last_seen_at).to be_nil
  end

  it 'não derruba o chat se o Redis falhar' do
    allow(Redis::Alfred).to receive(:set).and_raise(Redis::CannotConnectError)

    expect { registrar }.not_to raise_error
    expect(web_widget.site_last_seen_at).to be_nil
  end
end
