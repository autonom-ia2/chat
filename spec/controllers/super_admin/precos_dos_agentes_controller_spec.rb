require 'rails_helper'

# #3719, PR 5a: a página "Preços dos agentes" do super admin. Só o super admin entra. Erro na própria linha; a saída
# do 0 passa por uma prévia antes de gravar. A página é lida pelas marcas `data-agente`, `data-erro` e `data-previa`.
RSpec.describe 'Super Admin Preços dos agentes', type: :request do
  let(:super_admin) { create(:super_admin) }
  let(:caminho) { '/super_admin/precos_dos_agentes' }
  let(:config) { Autonomia::PrecosDosAgentes::CONFIG }
  let(:universal) { 'seguro_viagem_universal' }

  before { GlobalConfig.clear_cache(config) }
  after { GlobalConfig.clear_cache(config) }

  def pagina
    Nokogiri::HTML(response.body)
  end

  def gravado
    Autonomia::PrecosDosAgentes.ler(InstallationConfig.find_by(name: config)&.value)
  end

  def enviar(campos, extra = {})
    precos = campos.transform_values { |valores| { 'preco' => '', 'dias' => '', 'oferta' => '1' }.merge(valores) }
    patch caminho, params: { precos: precos, **extra }
  end

  it 'exige super admin' do
    get caminho

    expect(response).to have_http_status(:redirect)
  end

  it 'não abre nem grava para quem só é administrador de uma conta' do
    sign_in(create(:user, account: create(:account), role: :administrator), scope: :user)

    get caminho
    expect(response).to have_http_status(:redirect)

    enviar(universal => { 'preco' => '1,00' })
    expect(response).to have_http_status(:redirect)
    expect(InstallationConfig.find_by(name: config)).to be_nil
  end

  context 'with o super admin autenticado' do
    before { sign_in(super_admin, scope: :super_admin) }

    it 'mostra uma linha por agente, no padrão do código' do
      get caminho

      expect(response).to have_http_status(:ok)
      expect(pagina.css('[data-agente]').map { |linha| linha['data-agente'] }).to eq(Autonomia::PlanoDeAgente.agentes)
      expect(pagina.at_css('#precos_agente_de_cotacao_preco')['value']).to eq('497,00')
      expect(pagina.at_css("form[action='#{caminho}']").css('select')).to be_empty
    end

    it 'salva o que é válido e volta para a página' do
      enviar(universal => { 'preco' => '249,90', 'dias' => '10' })

      expect(response).to redirect_to(caminho)
      expect(gravado).to eq(universal => { 'preco_mensal_centavos' => 24_990, 'dias_gratis' => 10 })
    end

    it 'valor inválido: nada é gravado e o erro fica na própria linha' do
      enviar(universal => { 'preco' => '-1,00', 'dias' => '3651' })

      expect(response).to have_http_status(:unprocessable_entity)
      expect(pagina.css('[role="alert"] a').map { |link| link['href'] }).to eq(["#precos_#{universal}_preco", "#precos_#{universal}_dias"])
      linha = pagina.at_css("[data-agente='#{universal}']")
      expect(linha.at_css('details')['open']).not_to be_nil
      expect(linha.css('[data-erro]').map { |erro| erro['data-erro'] }).to eq(%w[preco dias])
      expect(linha.at_css('input[aria-invalid="true"]')).to be_present
      expect(InstallationConfig.find_by(name: config)).to be_nil
    end

    describe 'saída do 0' do
      let!(:zerado) do
        InstallationConfig.create!(name: config, value: { universal => { 'preco_mensal_centavos' => 0 } }, locked: false)
        Autonomia::PlanoDeAgente.create!(account: create(:account), agente: universal, preco_mensal_centavos: 0, moeda: 'BRL',
                                         dias_gratis: 7, gratis_desde: 3.days.ago, origem: 'contratacao')
      end

      it 'mostra a prévia das contas afetadas, com as liberadas à parte, e não grava' do
        Autonomia::PlanoDeAgente.create!(account: create(:account), agente: universal, preco_mensal_centavos: 0, moeda: 'BRL',
                                         dias_gratis: 7, gratis_desde: 3.days.ago, origem: 'contratacao', liberado: true)

        enviar(universal => { 'preco' => '297,00', 'dias' => '3' })

        expect(response).to have_http_status(:ok)
        linha = pagina.at_css("[data-previa] [data-previa-agente='#{universal}']")
        textos = 'super_admin.precos_dos_agentes'
        dias = I18n.t("#{textos}.dias_n", count: 3)
        expect(linha.text).to include(I18n.t("#{textos}.previa.com_dias", count: 1, preco: 'R$ 297,00', dias: dias))
        expect(linha.at_css('[data-previa-liberados]').text.strip).to eq(I18n.t("#{textos}.previa.liberados", count: 1))
        expect(gravado).to eq(universal => { 'preco_mensal_centavos' => 0 })
        expect(zerado.reload.preco_mensal_centavos).to eq(0)
      end

      it '"Salvar e aplicar" com a prévia de agora grava e aplica a saída do 0' do
        enviar(universal => { 'preco' => '297,00', 'dias' => '3' })
        assinatura = pagina.at_css('input[name="previa_de"]')['value']

        enviar({ universal => { 'preco' => '297,00', 'dias' => '3' } }, previa_de: assinatura)

        expect(response).to redirect_to(caminho)
        expect(flash[:notice]).to eq(I18n.t('super_admin.precos_dos_agentes.salvo_com_saida', count: 1))
        expect(gravado).to eq(universal => { 'preco_mensal_centavos' => 29_700, 'dias_gratis' => 3 })
        expect(zerado.reload).to have_attributes(preco_mensal_centavos: 29_700, dias_gratis: 3)
      end

      it 'valores mudados depois da prévia: mostra a prévia de novo, sem gravar' do
        enviar(universal => { 'preco' => '297,00' })
        assinatura = pagina.at_css('input[name="previa_de"]')['value']

        enviar({ universal => { 'preco' => '397,00' } }, previa_de: assinatura)

        expect(response).to have_http_status(:ok)
        expect(pagina.at_css('[data-previa]')).to be_present
        expect(zerado.reload.preco_mensal_centavos).to eq(0)
      end

      it 'uma conta entrou no 0 depois da prévia: mostra a prévia de novo, com a conta nova, sem gravar' do
        enviar(universal => { 'preco' => '297,00' })
        assinatura = pagina.at_css('input[name="previa_de"]')['value']
        Autonomia::PlanoDeAgente.create!(account: create(:account), agente: universal, preco_mensal_centavos: 0, moeda: 'BRL',
                                         dias_gratis: 7, gratis_desde: 1.day.ago, origem: 'contratacao')

        enviar({ universal => { 'preco' => '297,00' } }, previa_de: assinatura)

        expect(response).to have_http_status(:ok)
        expect(pagina.at_css('#previa-titulo').text.strip).to eq(I18n.t('super_admin.precos_dos_agentes.previa.titulo', count: 2))
        expect(zerado.reload.preco_mensal_centavos).to eq(0)
      end

      it 'só contas liberadas: a prévia não fala de aceite nem de pausa' do
        zerado.update!(liberado: true)

        enviar(universal => { 'preco' => '297,00' })

        expect(pagina.at_css('[data-previa-liberados]')).to be_present
        expect(response.body).not_to include(ERB::Util.html_escape(I18n.t('super_admin.precos_dos_agentes.previa.aceite')))
      end
    end

    it '`precos` fora do formato do formulário não derruba a página nem muda nada' do
      patch caminho, params: { precos: 'abc' }

      expect(response).to redirect_to(caminho)
      expect(InstallationConfig.find_by(name: config)).to be_nil
    end

    it 'JSON quebrado na configuração: a página abre e avisa' do
      InstallationConfig.create!(name: config, value: '{ quebrado', locked: false)

      get caminho

      expect(response).to have_http_status(:ok)
      expect(pagina.at_css('[data-config-quebrada]')).to be_present
    end

    it 'Redis fora na limpeza do cache: salvo, e a página diz o que fazer' do
      # Nos testes o after_commit do InstallationConfig não roda (a transação do exemplo não faz commit). Em produção a
      # limpeza do cache vem depois do commit, dentro do save: aqui o save grava e então o Redis falha.
      allow(Autonomia::PrecosDosAgentes::Formulario).to receive(:new).and_wrap_original do |novo|
        novo.call.tap do |formulario|
          allow(formulario).to receive(:salvar!).and_wrap_original do |salvar|
            salvar.call
            raise Redis::CannotConnectError
          end
        end
      end

      enviar(universal => { 'preco' => '249,90' })

      expect(response).to redirect_to(caminho)
      expect(flash[:alert]).to eq(I18n.t('super_admin.precos_dos_agentes.cache_fora'))
      expect(gravado).to eq(universal => { 'preco_mensal_centavos' => 24_990 })
    end
  end
end
