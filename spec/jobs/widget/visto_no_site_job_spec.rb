require 'rails_helper'

describe Widget::VistoNoSiteJob do
  let(:web_widget) { create(:channel_widget) }
  let(:agora) { Time.zone.parse('2026-12-14 10:40:00') }

  def gravar(origem: 'https://loja.example.com', botao: false, quando: agora)
    described_class.perform_now(web_widget.id, origem, botao, quando.to_i)
    web_widget.reload
  end

  it 'grava a origem, a hora e o botão do código' do
    gravar(botao: true)

    expect(web_widget).to have_attributes(site_last_seen_origin: 'https://loja.example.com', site_last_seen_at: agora,
                                          site_bubble_in_code: true)
  end

  it 'sem o botão (SDK antigo), mantém o da mesma origem e não herda o de outra' do
    gravar(botao: true)
    gravar(botao: nil)
    expect(web_widget.site_bubble_in_code).to be(true)

    gravar(origem: 'https://outra.example.com', botao: nil)
    expect(web_widget.site_bubble_in_code).to be_nil
  end

  it 'não volta para trás quando um sinal mais velho chega depois (o job que tentou de novo)' do
    gravar(botao: false)
    gravar(botao: true, quando: agora - 2.minutes)

    expect(web_widget).to have_attributes(site_last_seen_at: agora, site_bubble_in_code: false)
  end

  it 'ignora a central de ajuda deste chat e o domínio da plataforma' do
    create(:portal, account: web_widget.account, channel_web_widget: web_widget, custom_domain: 'ajuda.example.com')
    gravar(origem: 'https://ajuda.example.com')

    with_modified_env FRONTEND_URL: 'https://app.example.com' do
      gravar(origem: 'https://app.example.com')
    end

    expect(web_widget.site_last_seen_at).to be_nil
  end

  it 'conta o domínio de um portal que não é deste chat' do
    create(:portal, custom_domain: 'loja.example.com')
    gravar

    expect(web_widget.site_last_seen_origin).to eq('https://loja.example.com')
  end

  it 'não avisa os painéis da conta a cada visita' do
    conta = web_widget.account
    allow(Channel::WebWidget).to receive(:find_by).and_return(web_widget)
    allow(conta).to receive(:update_cache_key)
    gravar

    expect(conta).not_to have_received(:update_cache_key)
  end

  # #3931
  describe 'o aviso de que o chat está no ar' do
    let(:conta) { web_widget.account }
    let!(:admin) { create(:user, :administrator, account: conta) }
    let(:avisos) { Notification.where(notification_type: 'site_no_ar') }

    before do
      conta.enable_features!('conectar_site_novo')
      web_widget.update!(website_url: 'https://loja.example.com')
    end

    it 'sai depois de gravar o sinal do próprio site, uma vez só' do
      2.times { |vez| gravar(quando: agora + vez.hours) }

      expect(avisos.map(&:user)).to eq([admin])
      expect(web_widget.site_last_seen_at).to eq(agora + 1.hour)
    end

    it 'não sai na central de ajuda, mesmo que ela seja uma parte do site' do
      create(:portal, account: conta, channel_web_widget: web_widget, custom_domain: 'ajuda.loja.example.com')
      gravar(origem: 'https://ajuda.loja.example.com')

      expect(avisos).to be_empty
      expect(web_widget.site_aviso_no_ar_em).to be_nil
    end

    it 'falhou: o sinal já está gravado, e a nova tentativa do job avisa' do
      allow(Notification).to receive(:create!).and_raise(ActiveRecord::StatementInvalid, 'recusado')
      expect { gravar }.to raise_error(Widget::AvisoDeChatNoAr::NinguemRecebeu)
      expect(web_widget.reload.site_last_seen_at).to eq(agora)

      allow(Notification).to receive(:create!).and_call_original
      gravar
      expect(avisos.count).to eq(1)
    end
  end
end
