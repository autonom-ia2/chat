require 'rails_helper'

# #3719 PR 5b — a página "Cobrança do mês" do super admin: só o super admin entra, o mês vem do link e o CSV sai com
# as mesmas linhas. Lida pelas marcas `data-linha`, `data-total` e `data-vazio`.
RSpec.describe 'Super Admin Cobrança do mês', type: :request do
  let(:super_admin) { create(:super_admin) }
  let(:caminho) { '/super_admin/cobranca_do_mes' }
  let(:chave) { 'seguro_viagem_universal' }
  let(:conta) { create(:account, name: 'Corretora Exemplo') }

  before do
    plano = Autonomia::PlanoDeAgente.create!(account: conta, agente: chave, preco_mensal_centavos: 19_700, moeda: 'BRL', dias_gratis: 7,
                                             origem: 'contratacao', gratis_desde: Time.zone.local(2026, 11, 1))
    travel_to(Time.zone.local(2026, 11, 20, 15)) do
      Autonomia::AceiteDeAgente.create!(account: conta, plano: plano, agente: chave, acao: 'aceitou', de_onde: 'dias_gratis',
                                        preco_mensal_centavos: 19_700, moeda: 'BRL', cobra_desde: Date.new(2026, 12, 5),
                                        user_name: 'Ana Souza', versao_aviso: 'v1:x', texto_aviso: 'texto')
    end
  end

  def pagina
    Nokogiri::HTML(response.body)
  end

  it 'exige super admin' do
    get caminho

    expect(response).to have_http_status(:redirect)
  end

  describe 'com o super admin' do
    before { sign_in(super_admin, scope: :super_admin) }

    it 'mostra a linha e o total do mês, com as setas' do
      get caminho, params: { mes: '2026-12' }

      expect(response).to have_http_status(:ok)
      expect(pagina.at_css("[data-linha='#{conta.id}.#{chave}']").text).to include('Corretora Exemplo', 'R$ 197,00', '05/12/2026', 'Ana Souza')
      expect(pagina.at_css("[data-total='#{chave}'] [data-a-cobrar]").text).to eq('R$ 197,00')
      expect(pagina.at_css("a[href='#{caminho}?mes=2026-11']")).to be_present
    end

    it 'mês sem aceite: o vazio diz o que fazer, e as setas continuam' do
      get caminho, params: { mes: '2026-10' }

      expect(pagina.at_css('[data-vazio]')).to be_present
      expect(pagina.at_css("a[href='#{caminho}?mes=2026-09']")).to be_present
      expect(pagina.text).not_to include(I18n.t('super_admin.cobranca_do_mes.baixar_csv'))
    end

    it 'o CSV traz as mesmas linhas' do
      get "#{caminho}.csv", params: { mes: '2026-12' }

      expect(response.media_type).to eq('text/csv')
      expect(response.headers['Content-Disposition']).to include('cobranca-dos-agentes-2026-12.csv')
      expect(response.body).to include('Corretora Exemplo', '197,00')
    end
  end
end
