require 'rails_helper'

# #3719 PR 3c — a oferta e a cobrança do Agente de Cotação pela API da página Cotação. Começar, aceitar e parar é só do
# administrador da conta (decisão 6, regra do Financeiro): nem a função com a Cotação inteira grava. Ler o plano segue
# a porta da Cotação. A Cotação suspensa continua abrindo a página, para dizer o que aconteceu.
RSpec.describe 'Autonomia Insurance: oferta e plano', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, :administrator, account: account, name: 'Ana Souza') }
  let(:com_a_cotacao) do
    pessoa = create(:user, account: account, role: :agent)
    pessoa.account_users.find_by(account: account)
          .update!(custom_role: create(:custom_role, account: account, permissions: %w[insurance_view insurance_manage]))
    pessoa
  end
  let(:chave) { Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO }
  let(:config) { Autonomia::Insurance::Config }
  let(:base) { "/api/v1/accounts/#{account.id}/autonomia/insurance" }

  around { |example| with_modified_env(INSURANCE_QUOTING_ENABLED: 'true') { example.run } }

  before do
    marcar_corretora!(account)
    account.enable_features!('cotacao_oferta')
    preco = Autonomia::PrecosDosAgentes.de(chave).with(oferta_ligada: true)
    allow(Autonomia::PrecosDosAgentes).to receive(:de).and_call_original
    allow(Autonomia::PrecosDosAgentes).to receive(:de).with(chave).and_return(preco)
    allow(Autonomia::Agents::Config).to receive(:enabled?).and_return(true)
  end

  def criar_o_agente
    Autonomia::Agents::Agent.create!(account: account, name: 'Duda', agent_type: 'insurance_quote', status: :active, enabled: true)
  end

  def pedir(verbo, caminho, quem, params = {})
    send(verbo, "#{base}/#{caminho}", params: params, headers: quem.create_new_auth_token, as: :json)
    response.parsed_body
  end

  describe 'a oferta' do
    it 'o administrador lê o preço e começa: o plano nasce da oferta, sem contar os dias, e a página abre' do
      expect(pedir(:get, 'oferta', admin)['payload']).to include('dias_gratis' => 7, 'moeda' => 'BRL')

      expect(pedir(:post, 'oferta/comecar', admin)['payload']).to eq('pagina' => true)
      plano = config.plano(account)
      expect(plano).to have_attributes(origem: 'oferta', liberado: false, gratis_desde: nil)
      expect(config.oferta?(account)).to be(false)

      # Tocar de novo, já com o agente, responde como a primeira vez: sem outro plano e sem mexer no começo dos dias.
      criar_o_agente
      pedir(:post, 'oferta/comecar', admin)
      expect(response).to have_http_status(:ok)
      expect(Autonomia::PlanoDeAgente.where(account_id: account.id).count).to eq(1)
      expect(config.plano(account).gratis_desde).to be_nil
    end

    it 'um agente de antes, já apagado, não gasta os dias da oferta: contam do agente novo' do
      antigo = criar_o_agente
      antigo.update_columns(created_at: 40.days.ago, deleted_at: 39.days.ago) # rubocop:disable Rails/SkipsModelValidations

      pedir(:post, 'oferta/comecar', admin)
      expect(config.plano(account).gratis_desde).to be_nil
      criar_o_agente

      expect(Autonomia::Agents::Contratados::Gratis.estado(account, chave))
        .to have_attributes(situacao: 'gratis', dias_restantes: 7)
    end

    it 'o "OK, quero continuar" depois de um agente de antes, já apagado, não traz os dias dele: o começo é o agente novo' do
      antigo = criar_o_agente
      antigo.update_columns(created_at: 40.days.ago, deleted_at: 39.days.ago) # rubocop:disable Rails/SkipsModelValidations

      pedir(:post, 'oferta/comecar', admin)
      novo = criar_o_agente
      janela = pedir(:get, 'plano', admin).dig('payload', 'janelas', 'aceitar')
      pedir(:post, 'plano/aceitar', admin, versao: janela['versao'])

      expect(response).to have_http_status(:ok)
      expect(config.plano(account).gratis_desde).to be_within(1.second).of(novo.created_at)
      expect(Autonomia::Agents::Contratados::Gratis.estado(account, chave))
        .to have_attributes(situacao: 'gratis', dias_restantes: 7)
    end

    it 'com um agente antigo ainda na conta, a oferta conta os dias de hoje e a faixa não diz que o preço saiu do 0' do
      criar_o_agente.update_columns(created_at: 60.days.ago) # rubocop:disable Rails/SkipsModelValidations

      pedir(:post, 'oferta/comecar', admin)
      expect(config.plano(account).gratis_desde).to be_within(1.minute).of(Time.current)
      expect(Autonomia::Agents::Contratados::Gratis.para_tela(account, chave)).to include('situacao' => 'gratis', 'saiu_do_zero' => false)
    end

    it 'o plano começado pelo super admin também: o agente de antes, já apagado, não faz a Cotação nascer pausada' do
      antigo = criar_o_agente
      antigo.update_columns(created_at: 60.days.ago, deleted_at: 50.days.ago) # rubocop:disable Rails/SkipsModelValidations
      Autonomia::PlanosDeAgente.comecar!(account: account, agente: chave, origem: 'super_admin', gratis_desde: nil)

      expect(Autonomia::Agents::Contratados::Gratis.estado(account, chave).situacao).to eq('gratis')
    end

    it 'a função com a Cotação inteira não começa nem lê o preço (403): começar é plano com a Hub2You' do
      expect(pedir(:get, 'oferta', com_a_cotacao)).to include('error' => 'somente_administrador')
      expect(response).to have_http_status(:forbidden)

      expect(pedir(:post, 'oferta/comecar', com_a_cotacao)).to include('error' => 'somente_administrador')
      expect(response).to have_http_status(:forbidden)
      expect(config.plano(account)).to be_nil
    end

    it 'sem a oferta para a conta (flag desligada): 404 para todos, e nada é gravado' do
      account.disable_features!('cotacao_oferta')
      [admin, com_a_cotacao].each do |quem|
        pedir(:post, 'oferta/comecar', quem)
        expect(response).to have_http_status(:not_found)
      end
      expect(config.plano(account)).to be_nil
    end
  end

  describe 'o plano' do
    before { pedir(:post, 'oferta/comecar', admin) }

    it 'antes do agente: os dias guardados, sem janela, e aceitar ainda não existe (404)' do
      payload = pedir(:get, 'plano', admin)['payload']
      expect(payload).to include('agente_criado' => false, 'bloqueada' => false, 'janelas' => {}, 'situacao' => 'gratis')

      pedir(:post, 'plano/aceitar', admin, versao: 'qualquer')
      expect(response).to have_http_status(:not_found)
    end

    it 'com o agente, o administrador aceita com a versão da janela' do
      criar_o_agente
      janela = pedir(:get, 'plano', admin).dig('payload', 'janelas', 'aceitar')
      expect(janela).to include('versao')

      pedir(:post, 'plano/aceitar', admin, versao: janela['versao'])

      expect(response).to have_http_status(:ok)
      expect(Autonomia::AceiteDeAgente.where(account_id: account.id).count).to eq(1)
    end

    it 'a função com a Cotação lê quem resolve, sem janela, e não aceita, não para nem lê o histórico (403)' do
      criar_o_agente
      expect(pedir(:get, 'plano', com_a_cotacao)['payload'])
        .to include('pode_mudar' => false, 'janelas' => {}, 'quem_resolve' => ['Ana Souza'])

      %w[aceitar parar].each do |acao|
        expect(pedir(:post, "plano/#{acao}", com_a_cotacao, versao: 'qualquer')).to include('error' => 'somente_administrador')
        expect(response).to have_http_status(:forbidden)
      end
      pedir(:get, 'plano/historico', com_a_cotacao)
      expect(response).to have_http_status(:forbidden)
      expect(Autonomia::AceiteDeAgente.count).to eq(0)
    end
  end

  describe 'sem plano e suspensa' do
    it 'a Cotação liberada pela marca não tem plano: payload nulo' do
      config.enable_for!(account)

      expect(pedir(:get, 'plano', admin)).to eq('payload' => nil)
    end

    it 'suspensa, a página continua abrindo (a conexão e o plano respondem) e o agente não cota' do
      config.enable_for!(account)
      config.bloquear!(account)

      pedir(:get, 'plano', admin)
      expect(response).to have_http_status(:ok)
      pedir(:get, 'connection', admin)
      expect(response).to have_http_status(:ok)
      expect(config.pagina?(account.reload)).to be(true)
      expect(config.enabled?(account)).to be(false)
    end

    it 'suspensa, nada se grava pela página: nem criar o agente, nem aceitar' do
      pedir(:post, 'oferta/comecar', admin)
      config.bloquear!(account)

      pedir(:post, 'quote_agent', admin, name: 'Duda')
      expect(response).to have_http_status(:not_found)
      expect(Autonomia::Agents::Agent.where(account_id: account.id).count).to eq(0)
      pedir(:post, 'plano/aceitar', admin, versao: 'qualquer')
      expect(response).to have_http_status(:not_found)
    end
  end
end
