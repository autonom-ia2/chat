require 'rails_helper'

describe Widget::VistoNoSiteService do
  let(:web_widget) { create(:channel_widget) }

  def registrar(pagina: 'https://loja.example.com/produtos?cliente=ana', botao: 'channel', esquema_do_chat: 'https')
    described_class.new(web_widget: web_widget, pagina: pagina, botao: botao, esquema_do_chat: esquema_do_chat).perform
  end

  def soltar_travas
    Redis::Alfred.scan_each(match: "WIDGET::VISTO_NO_SITE::#{web_widget.id}*") { |chave| Redis::Alfred.delete(chave) }
  end

  before { soltar_travas }

  it 'manda ao job só a origem da página, o botão do código e a hora' do
    freeze_time do
      expect { registrar(botao: 'code') }
        .to have_enqueued_job(Widget::VistoNoSiteJob).with(web_widget.id, 'https://loja.example.com', true, Time.current.to_i)
    end
  end

  it 'mantém a porta que não é a padrão e não sabe o botão sem o parâmetro do SDK' do
    expect { registrar(pagina: 'http://loja.example.com:8080/', botao: nil) }
      .to have_enqueued_job(Widget::VistoNoSiteJob).with(web_widget.id, 'http://loja.example.com:8080', nil, anything)
  end

  it 'deixa passar no máximo um sinal por minuto por canal, venha de que origem vier' do
    registrar
    expect { registrar(pagina: 'https://outra.example.com/', botao: 'code') }.not_to have_enqueued_job(Widget::VistoNoSiteJob)
  end

  it 'não manda de novo a mesma origem e o mesmo código dentro do intervalo' do
    registrar
    Redis::Alfred.delete("WIDGET::VISTO_NO_SITE::#{web_widget.id}")

    expect { registrar }.not_to have_enqueued_job(Widget::VistoNoSiteJob)
    expect { registrar(botao: 'code') }.to have_enqueued_job(Widget::VistoNoSiteJob)
  end

  it 'a mesma página vista de novo não gasta a vez do canal: o código novo colado logo depois passa' do
    registrar
    Redis::Alfred.delete("WIDGET::VISTO_NO_SITE::#{web_widget.id}")
    registrar

    expect { registrar(botao: 'code') }.to have_enqueued_job(Widget::VistoNoSiteJob)
  end

  it 'a origem que perdeu para o teto do canal tenta de novo na próxima visita' do
    registrar
    registrar(pagina: 'https://outra.example.com/')
    Redis::Alfred.delete("WIDGET::VISTO_NO_SITE::#{web_widget.id}")

    expect { registrar(pagina: 'https://outra.example.com/') }.to have_enqueued_job(Widget::VistoNoSiteJob)
  end

  it 'ignora endereço vazio, inválido ou que não é de página web' do
    ['', nil, 'nao é url', 'file:///index.html', 'javascript:alert(1)'].each do |pagina|
      expect { registrar(pagina: pagina) }.not_to have_enqueued_job(Widget::VistoNoSiteJob)
    end
  end

  it 'com domínios permitidos, só conta as visitas onde o navegador abre o chat' do
    web_widget.update!(allowed_domains: 'loja.example.com, *.parceiro.example.com')

    expect { registrar(pagina: 'https://outro.example.com/') }.not_to have_enqueued_job(Widget::VistoNoSiteJob)
    expect { registrar(pagina: 'https://blog.parceiro.example.com/') }.to have_enqueued_job(Widget::VistoNoSiteJob)
    soltar_travas
    expect { registrar(pagina: 'https://loja.example.com/') }.to have_enqueued_job(Widget::VistoNoSiteJob)
  end

  it 'com domínios permitidos, segue a porta e o esquema como o navegador' do
    web_widget.update!(allowed_domains: 'loja.example.com, http://teste.example.com, painel.example.com:8443')

    expect { registrar(pagina: 'https://loja.example.com:8443/') }.not_to have_enqueued_job(Widget::VistoNoSiteJob)
    expect { registrar(pagina: 'http://loja.example.com/') }.not_to have_enqueued_job(Widget::VistoNoSiteJob)
    expect { registrar(pagina: 'https://painel.example.com:8443/') }.to have_enqueued_job(Widget::VistoNoSiteJob)
    soltar_travas
    expect { registrar(pagina: 'https://teste.example.com/') }.to have_enqueued_job(Widget::VistoNoSiteJob)
    soltar_travas
    expect { registrar(pagina: 'http://loja.example.com/', esquema_do_chat: 'http') }.to have_enqueued_job(Widget::VistoNoSiteJob)
  end

  it 'o Redis falhou na vez do canal: a próxima visita da mesma origem passa' do
    chave_do_canal = "WIDGET::VISTO_NO_SITE::#{web_widget.id}"
    falhou = false
    allow(Redis::Alfred).to receive(:set).and_wrap_original do |original, chave, *args, **opcoes|
      if chave == chave_do_canal && !falhou
        falhou = true
        raise Redis::CannotConnectError
      end
      original.call(chave, *args, **opcoes)
    end

    expect { registrar }.not_to have_enqueued_job(Widget::VistoNoSiteJob)
    expect { registrar }.to have_enqueued_job(Widget::VistoNoSiteJob)
  end

  it 'não derruba o chat se o Redis falhar' do
    allow(Redis::Alfred).to receive(:set).and_raise(Redis::CannotConnectError)

    expect { registrar }.not_to raise_error
  end
end
