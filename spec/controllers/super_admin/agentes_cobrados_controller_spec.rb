require 'rails_helper'

# #3719 PR 5b — a aba "Agentes cobrados" da conta no super admin: começar o plano, liberar e tirar a liberação e parar
# a cobrança (decisão 11). CAMINHO DO DINHEIRO: cada ação tem o caminho feliz e o triste.
RSpec.describe 'Super Admin Agentes cobrados', type: :request do
  let(:super_admin) { create(:super_admin, name: 'Rita Lima', email: 'rita@exemplo.com') }
  let(:account) { create(:account) }
  let(:admin) { create(:user, :administrator, account: account, name: 'Ana Souza') }
  let(:chave) { 'seguro_viagem_universal' }
  let(:gratis) { Autonomia::Agents::Contratados::Gratis }
  let(:sao_paulo) { ActiveSupport::TimeZone['America/Sao_Paulo'] }
  let(:comeco) { Time.zone.local(2026, 11, 2, 10, 0, 0) }
  let(:agente) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'sdr', instruction: 'retrato',
                                     config: { 'contratado' => { 'modelo' => chave, 'nome_agente' => 'Bia' } }).tap do |criado|
      criado.update_columns(created_at: comeco) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  def acao(nome, **params)
    post "/super_admin/accounts/#{account.id}/agentes_cobrados/#{chave}/#{nome}", params: params
  end

  def pagina
    get "/super_admin/accounts/#{account.id}"
    Nokogiri::HTML(response.body)
  end

  def cartao(nome = chave) = pagina.at_css("[data-agente-cobrado='#{nome}']")

  def em(ano, mes, dia, &)
    travel_to(sao_paulo.local(ano, mes, dia, 12), &)
  end

  it 'exige super admin' do
    acao(:liberar)

    expect(response).to have_http_status(:redirect)
    expect(gratis.estado(account, chave).situacao).not_to eq('liberado')
  end

  describe 'com o super admin' do
    before { sign_in(super_admin, scope: :super_admin) }

    it 'conta sem plano: o cartão oferece começar com o preço que vai valer, e começar grava o plano' do
      expect(cartao.text).to include(I18n.t('super_admin.agentes_cobrados.acoes.comecar', preco: 'R$ 197,00'))

      acao(:comecar)

      expect(response).to redirect_to("/super_admin/accounts/#{account.id}?aba=agentes_cobrados")
      expect(Autonomia::PlanoDeAgente.de(account, chave)).to have_attributes(preco_mensal_centavos: 19_700, origem: 'super_admin')
      acao(:comecar)
      expect(flash[:notice]).to eq(I18n.t('super_admin.agentes_cobrados.avisos.ja_tem_plano'))
    end

    it 'preço 0 não é liberação: o cartão diz o preço e oferece liberar, não tirar' do
      Autonomia::PlanoDeAgente.create!(account: account, agente: chave, preco_mensal_centavos: 0, moeda: 'BRL', dias_gratis: 7,
                                       origem: 'contratacao', gratis_desde: comeco)

      expect(cartao.text).to include(I18n.t('super_admin.agentes_cobrados.situacoes.preco_zero'))
      expect(cartao.text).not_to include(I18n.t('super_admin.agentes_cobrados.acoes.tirar_liberacao'))
    end

    it 'o cartão do Agente de Cotação ainda é só leitura (os botões chegam no 3b)' do
      expect(cartao('agente_de_cotacao').text).to include(I18n.t('super_admin.agentes_cobrados.notas.cotacao'))
      expect(cartao('agente_de_cotacao').css('form')).to be_empty
    end

    # #3719 PR 3a: liberar e tirar a liberação da Cotação passam pela marca dela, espelhada no plano.
    it 'liberar e tirar a liberação da Cotação mexem na marca e no plano juntos' do
      post "/super_admin/accounts/#{account.id}/agentes_cobrados/agente_de_cotacao/liberar"
      expect(Autonomia::Insurance::Config.account_enabled?(account.reload)).to be(true)
      expect(Autonomia::PlanoDeAgente.de(account, 'agente_de_cotacao')).to have_attributes(liberado: true, origem: 'super_admin')

      post "/super_admin/accounts/#{account.id}/agentes_cobrados/agente_de_cotacao/tirar_liberacao"
      expect(Autonomia::Insurance::Config.account_enabled?(account.reload)).to be(false)
      expect(Autonomia::PlanoDeAgente.de(account, 'agente_de_cotacao').liberado?).to be(false)
    end

    it 'agente fora do catálogo de planos: 404' do
      post "/super_admin/accounts/#{account.id}/agentes_cobrados/outro_agente/liberar"
      expect(response).to have_http_status(:not_found)
    end

    it 'liberar a conta pausada: o agente volta na hora; tirar a liberação pausa de novo' do
      agente
      em(2026, 11, 20) do
        expect(gratis.pausado?(agente)).to be(true)

        acao(:liberar)
        expect(gratis.pausado?(agente.reload)).to be(false)
        expect(Autonomia::PlanoDeAgente.de(account, chave)).to have_attributes(liberado: true, origem: 'super_admin')
        expect(pagina.text).to include(I18n.t('super_admin.agentes_cobrados.tirar_liberacao.pausa', dia: '09/11/2026'))

        acao(:tirar_liberacao)
        expect(gratis.pausado?(agente.reload)).to be(true)
        expect(Autonomia::Agents::Contratados::Liberacao.liberado?(account.reload, chave)).to be(false)
      end
    end

    it 'parar: a mesma janela do cliente, e a linha aparece no histórico do cliente com o nome e o e-mail do super admin' do
      cobranca = Autonomia::PlanosDeAgente::Cobranca.new(agent: agente, user: admin)
      em(2026, 11, 5) do
        cobranca.aceitar(versao: cobranca.estado(administrador: true).dig('janelas', 'aceitar', 'versao'))
        janela = cobranca.estado(administrador: true).dig('janelas', 'parar')
        expect(pagina.text).to include(janela['titulo'])

        acao(:parar, versao: janela['versao'])
      end

      expect(flash[:notice]).to eq(I18n.t('super_admin.agentes_cobrados.avisos.parado', ate: '09/11/2026'))
      expect(cobranca.historico.first).to include('acao' => 'parou', 'por' => 'Super admin: Rita Lima · rita@exemplo.com')
      expect(Autonomia::AceiteDeAgente.ultima(account, chave)).to have_attributes(user_id: nil)
    end

    it 'parar o que já está parado não grava outra linha; sem aceite, recusa com o motivo' do
      cobranca = Autonomia::PlanosDeAgente::Cobranca.new(agent: agente, user: admin)
      em(2026, 11, 5) do
        acao(:parar, versao: 'qualquer')
        expect(flash[:alert]).to eq(I18n.t('super_admin.agentes_cobrados.avisos.recusa.nada_a_parar'))

        cobranca.aceitar(versao: cobranca.estado(administrador: true).dig('janelas', 'aceitar', 'versao'))
        cobranca.parar(versao: cobranca.estado(administrador: true).dig('janelas', 'parar', 'versao'))
        expect(cartao.text).to include(I18n.t('super_admin.agentes_cobrados.situacoes.parada', dia: '09/11/2026'))

        expect { acao(:parar, versao: 'velha') }.not_to change(Autonomia::AceiteDeAgente, :count)
      end
    end

    it 'janela velha (a situação mudou) recusa sem gravar' do
      cobranca = Autonomia::PlanosDeAgente::Cobranca.new(agent: agente, user: admin)
      em(2026, 11, 5) do
        cobranca.aceitar(versao: cobranca.estado(administrador: true).dig('janelas', 'aceitar', 'versao'))

        expect { acao(:parar, versao: 'v1:parar:velha') }.not_to change(Autonomia::AceiteDeAgente, :count)
      end
      expect(flash[:alert]).to eq(I18n.t('super_admin.agentes_cobrados.avisos.recusa.aviso_mudou'))
    end
  end
end
