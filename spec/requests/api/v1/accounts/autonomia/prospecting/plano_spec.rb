require 'rails_helper'

# #3912 PR 3 — a cobrança da Prospecção pela página dela. Aceitar e parar é só do administrador da conta; quem usa a
# Prospecção vê a faixa com quem resolve. Na pausa (os dias grátis acabaram sem o OK), só a busca nova é recusada
# (decisão 3): o resto da Prospecção continua, e o OK traz a busca de volta na hora.
RSpec.describe 'Autonomia Prospecting: plano', type: :request do
  let(:account) { create(:account) }
  # Criada sempre: é ela quem resolve (`quem_resolve`), também nos exemplos em que só a função pede.
  let!(:admin) { create(:user, :administrator, account: account, name: 'Ana Souza') }
  let(:com_a_prospeccao) do
    pessoa = create(:user, account: account, role: :agent)
    pessoa.account_users.find_by(account: account)
          .update!(custom_role: create(:custom_role, account: account, permissions: %w[prospecting_view prospecting_manage]))
    pessoa
  end
  let(:chave) { Autonomia::PlanoDeAgente::PROSPECCAO }
  let(:config) { Autonomia::Prospecting::Config }
  let(:base) { "/api/v1/accounts/#{account.id}/autonomia/prospecting" }
  let(:escopo) { 'autonomia.planos_de_agente' }

  before { Autonomia::Prospecting::Setting.for_account(account).update!(provider: 'mock') }

  def comecar(desde)
    Autonomia::PlanosDeAgente.comecar!(account: account, agente: chave, origem: 'oferta', gratis_desde: desde)
  end

  def pedir(verbo, caminho, quem, params = {})
    send(verbo, "#{base}/#{caminho}", params: params, headers: quem.create_new_auth_token, as: :json)
    response.parsed_body
  end

  def buscar(quem = admin)
    pedir(:post, 'searches', quem, search: { query: 'padaria', location: 'Curitiba, PR', requested_limit: 20 })
  end

  def janela(tipo) = pedir(:get, 'plano', admin).dig('payload', 'janelas', tipo)

  describe 'nos dias grátis' do
    before { comecar(Time.current) }

    it 'o administrador lê a janela com o nome da Prospecção, aceita, e a de parar fala das buscas novas', :aggregate_failures do
      aceitar = janela('aceitar')
      nome = I18n.t("#{escopo}.prospeccao.nome")
      expect(aceitar['titulo']).to eq(I18n.t("#{escopo}.aceitar.titulo", nome: nome))

      pedir(:post, 'plano/aceitar', admin, versao: aceitar['versao'])

      expect(response).to have_http_status(:ok)
      expect(Autonomia::AceiteDeAgente.where(account_id: account.id, agente: chave).count).to eq(1)
      parar = janela('parar')
      expect(parar['itens'].pluck('titulo')).to include(I18n.t("#{escopo}.prospeccao.parar.depois.titulo"))
      expect(pedir(:get, 'plano/historico', admin)['historico'].sole).to include('acao' => 'aceitou', 'por' => 'Ana Souza')
    end

    it 'a janela lida numa conta não confirma a cobrança em outra com o mesmo texto (409)', :aggregate_failures do
      outra = create(:account)
      Autonomia::PlanosDeAgente.comecar!(account: outra, agente: chave, origem: 'oferta', gratis_desde: Time.current)
      da_outra = Autonomia::PlanosDeAgente::Cobranca.da_prospeccao(outra, user: admin).estado(administrador: true)

      pedir(:post, 'plano/aceitar', admin, versao: da_outra.dig('janelas', 'aceitar', 'versao'))

      expect(response).to have_http_status(:conflict)
      expect(Autonomia::AceiteDeAgente.count).to eq(0)
    end

    it 'a função com a Prospecção lê quem resolve, sem janela, e não aceita, não para nem lê o histórico (403)', :aggregate_failures do
      expect(pedir(:get, 'plano', com_a_prospeccao)['payload'])
        .to include('pode_mudar' => false, 'janelas' => {}, 'quem_resolve' => ['Ana Souza'])

      %w[aceitar parar].each do |acao|
        expect(pedir(:post, "plano/#{acao}", com_a_prospeccao, versao: 'qualquer')).to include('error' => 'somente_administrador')
        expect(response).to have_http_status(:forbidden)
      end
      pedir(:get, 'plano/historico', com_a_prospeccao)
      expect(response).to have_http_status(:forbidden)
      expect(Autonomia::AceiteDeAgente.count).to eq(0)
    end

    it 'a busca nova é feita' do
      expect(buscar.dig('payload', 'search', 'id')).to be_present
      expect(response).to have_http_status(:created)
    end

    # Parar só existe depois do OK: quem aceitou nos dias grátis e parou continua buscando até o último dia.
    it 'parada nos dias grátis, a pausa chega depois do último dia, e a recusa diz que a cobrança foi parada' do
      pedir(:post, 'plano/aceitar', admin, versao: janela('aceitar')['versao'])
      pedir(:post, 'plano/parar', admin, versao: janela('parar')['versao'])
      expect(response).to have_http_status(:ok)
      buscar
      expect(response).to have_http_status(:created)

      travel_to(10.days.from_now) do
        expect(buscar).to include('code' => 'prospecting.buscas_pausadas',
                                  'error' => I18n.t('autonomia.prospecting.errors.buscas_pausadas.parou'))
      end
    end
  end

  describe 'na pausa' do
    before { comecar(10.days.ago) }

    it 'a busca nova é recusada com a frase que leva ao OK, sem gravar busca; as listas continuam', :aggregate_failures do
      expect(buscar).to include('code' => 'prospecting.buscas_pausadas',
                                'error' => I18n.t('autonomia.prospecting.errors.buscas_pausadas.gratis'))
      expect(response).to have_http_status(:payment_required)
      expect(Autonomia::Prospecting::Search.where(account_id: account.id)).to be_empty

      pedir(:get, 'lists', admin)
      expect(response).to have_http_status(:ok)
    end

    it 'a janela de aceitar diz que as buscas voltam na hora, e o OK as traz de volta', :aggregate_failures do
      aceitar = janela('aceitar')
      texto = Autonomia::PlanosDeAgente::TextoDaJanela
      hoje = Autonomia::Agents::Contratados::Gratis.estado(account, chave).hoje
      esperado = I18n.t("#{escopo}.prospeccao.aceitar.quando.pausa.texto",
                        preco: texto.preco(config.plano(account)), cobra: texto.data(hoje), fim_mes: texto.data((hoje >> 1) - 1))
      expect(aceitar['itens'].pluck('texto')).to include(esperado)

      pedir(:post, 'plano/aceitar', admin, versao: aceitar['versao'])
      expect(response).to have_http_status(:ok)
      expect(config.buscas_pausadas?(account)).to be(false)
      expect(buscar.dig('payload', 'search', 'id')).to be_present
      expect(response).to have_http_status(:created)
    end

    it 'a marca do super admin libera a conta pausada: a busca nova é feita' do
      config.enable_for!(account)

      expect(buscar.dig('payload', 'search', 'id')).to be_present
      expect(response).to have_http_status(:created)
    end

    it 'a marca do super admin libera: sem pausa' do
      config.enable_for!(account)

      expect(config.buscas_pausadas?(account)).to be(false)
    end
  end

  describe 'sem plano' do
    it 'a Prospecção liberada pela marca não tem plano: payload nulo, e aceitar não existe (404)', :aggregate_failures do
      config.enable_for!(account)

      expect(pedir(:get, 'plano', admin)).to eq('payload' => nil)
      pedir(:post, 'plano/aceitar', admin, versao: 'qualquer')
      expect(response).to have_http_status(:not_found)
      expect(config.buscas_pausadas?(account)).to be(false)
    end
  end
end
