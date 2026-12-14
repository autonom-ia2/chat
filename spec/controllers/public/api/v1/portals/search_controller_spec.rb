require 'rails_helper'

RSpec.describe 'Public Help Center search', type: :request do
  let(:account) { create(:account) }
  let(:author) { create(:user, account: account) }
  let(:portal) do
    create(:portal, account: account, custom_domain: 'www.example.com',
                    config: { allowed_locales: %w[en pt_BR], default_locale: 'en', layout: layout })
  end

  # O upstream confere o croata; no fork o croata está desligado (`languages.rb`), então a contagem é a do pt_BR.
  result_labels = {
    1 => 'Um resultado encontrado',
    2 => 'Encontrados 2 resultados',
    21 => 'Encontrados 21 resultados'
  }.freeze

  %w[classic documentation].each do |portal_layout|
    context "with the #{portal_layout} layout" do
      let(:layout) { portal_layout }

      it 'keeps search result pages out of search engines without a canonical link' do
        create(:article, account: account, portal: portal, author: author, locale: 'pt_BR', title: 'matchingcase')

        get "/hc/#{portal.slug}/pt_BR/search", params: { query: 'matchingcase', page: 1 }

        expect(response).to have_http_status(:success)
        expect(response.headers['X-Robots-Tag']).to eq('noindex')
        expect(Nokogiri::HTML5(response.body).css('head link[rel="canonical"]')).to be_empty
      end

      result_labels.each do |count, expected|
        it "renders the Portuguese count for #{count} matching articles" do
          # O slug do fork é "<segundo>-<título>", sem sufixo aleatório (#3119): artigos de mesmo título no mesmo segundo
          # colidiriam, então cada um leva o seu.
          Array.new(count) do |indice|
            create(:article, account: account, portal: portal, author: author, locale: 'pt_BR', slug: "matchingcase-#{indice}",
                             title: 'matchingcase', content: 'Search count regression')
          end

          get "/hc/#{portal.slug}/pt_BR/search", params: { query: 'matchingcase' }

          expect(response).to have_http_status(:success)
          expect(response.body).to include(expected)
        end
      end

      it 'shows the empty result message for a nonmatching query' do
        create(:article, account: account, portal: portal, author: author, locale: 'pt_BR', title: 'matchingcase')

        get "/hc/#{portal.slug}/pt_BR/search", params: { query: 'missingcase' }

        expect(response).to have_http_status(:success)
        expect(response.body).to include('Nenhum resultado encontrado para')
        expect(response.body).not_to include('Encontrados')
      end
    end
  end
end
