require 'rails_helper'

# Vigias e avisos do Guia (#935): só administrador; cada pessoa vê só os avisos dela (AC-I7).
RSpec.describe 'Guia da Plataforma — vigias e avisos', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:outro_admin) { create(:user, account: account, role: :administrator) }
  let(:agente) { create(:user, account: account, role: :agent) }
  let(:vigias) { "/api/v1/accounts/#{account.id}/autonomia/vigias" }
  let(:avisos) { "/api/v1/accounts/#{account.id}/autonomia/avisos" }
  let(:corpo) do
    { nome: 'Conexão caída', gravidade: 'urgente',
      leitura: { rota: 'inboxes', medida: { tipo: 'contagem', onde: { reauthorization_required: true } } },
      gatilho: { acima_de: 0 } }
  end

  before { allow(Autonomia::Guide::Seed).to receive(:eligible?).and_return(true) }

  def aviso!(user, estado: 'novo')
    Autonomia::Guide::Aviso.create!(account: account, user: user, chave: SecureRandom.hex, estado: estado,
                                    texto: 'Conexão caída: 1 agora.', sinal: { 'sinais' => [{ 'vigia_id' => 1, 'valor' => 1 }] })
  end

  describe 'vigias' do
    it 'o administrador cria, lê, ajusta e apaga', :aggregate_failures do
      post vigias, params: corpo, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:created)
      vigia = Autonomia::Guide::Vigia.last
      expect(vigia).to have_attributes(account_id: account.id, criado_por_id: admin.id, nome: 'Conexão caída', origem: 'pessoa')
      expect(vigia.leitura).to eq('rota' => 'inboxes', 'medida' => { 'tipo' => 'contagem', 'onde' => { 'reauthorization_required' => true } })

      get vigias, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body['vigias'].pluck('id')).to eq([vigia.id])

      patch "#{vigias}/#{vigia.id}", params: { ativa: false }, headers: admin.create_new_auth_token, as: :json
      expect(vigia.reload.ativa).to be(false)

      delete "#{vigias}/#{vigia.id}", headers: admin.create_new_auth_token, as: :json
      expect(Autonomia::Guide::Vigia.exists?(vigia.id)).to be(false)
    end

    it 'recusa leitura que não é da conta e gatilho sem número', :aggregate_failures do
      post vigias, params: corpo.merge(leitura: { rota: 'nao/existe', medida: { tipo: 'contagem' } }),
                   headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to include('nao/existe')

      post vigias, params: corpo.merge(gatilho: {}), headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'soma e maior precisam do campo' do
      post vigias, params: corpo.merge(leitura: { rota: 'automation_rules', medida: { tipo: 'maior' } }),
                   headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body['error']).to include('Campo is required')
    end

    # #4081: a vigia de um campo que não existe ficaria ligada e calada para sempre.
    it 'só aceita a vigia de um campo que a leitura traz, ao criar e ao trocar a leitura', :aggregate_failures do
      create(:automation_rule, account: account)
      certa = { rota: 'automation_rules', medida: { tipo: 'maior', campo: 'disparos.ultimas_24h' } }
      errada = certa.deep_merge(medida: { campo: 'disparos.ontem' })

      post vigias, params: corpo.merge(leitura: errada), headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to include('não traz o número pedido')
      expect(Autonomia::Guide::Vigia.count).to eq(0)

      post vigias, params: corpo.merge(leitura: certa), headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:created)

      patch "#{vigias}/#{response.parsed_body['id']}", params: { leitura: errada }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(Autonomia::Guide::Vigia.last.medida['campo']).to eq('disparos.ultimas_24h')
    end

    # O agente que ainda não respondeu ninguém não tem confiança média: o campo vem vazio, e o pedido está certo.
    it 'aceita a vigia de um número que ainda não apareceu', :aggregate_failures do
      account.update!(internal_attributes: account.internal_attributes.merge('autonomia_agents_enabled' => true))
      agente = Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'custom', status: :active, enabled: true,
                                                instruction: 'Atenda.')
      confianca = { rota: 'autonomia/agents/:id/analytics', parametros: { id: agente.id }, medida: { tipo: 'valor', campo: 'avg_confidence' } }

      with_modified_env AUTONOMIA_AGENTS_ENABLED: 'true' do
        post vigias, params: corpo.merge(leitura: confianca, gatilho: { abaixo_de: 0.6 }), headers: admin.create_new_auth_token, as: :json
        expect(response).to have_http_status(:created)

        post vigias, params: corpo.merge(leitura: confianca.deep_merge(medida: { campo: 'confianca' })),
                     headers: admin.create_new_auth_token, as: :json
        expect(response).to have_http_status(:unprocessable_entity)
      end
    end

    # A leitura é medida com a permissão do dono: conferir com uma pessoa e medir com outra aceitaria vigia que nunca mede.
    it 'quem troca a leitura vira o dono; quem só muda o resto, não', :aggregate_failures do
      vigia = Autonomia::Guide::Vigia.create!(corpo.deep_stringify_keys.merge('account' => account, 'criado_por' => admin))

      patch "#{vigias}/#{vigia.id}", params: { nome: 'Outro nome' }, headers: outro_admin.create_new_auth_token, as: :json
      expect(vigia.reload).to have_attributes(nome: 'Outro nome', criado_por_id: admin.id)

      patch "#{vigias}/#{vigia.id}", params: { leitura: { rota: 'labels', medida: { tipo: 'contagem' } } },
                                     headers: outro_admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
      expect(vigia.reload.criado_por_id).to eq(outro_admin.id)
    end

    # AC-I4: no máximo 20 vigias por conta.
    it 'não passa de 20 vigias por conta', :aggregate_failures do
      20.times { |indice| Autonomia::Guide::Vigia.create!(corpo.deep_stringify_keys.merge('account' => account, 'nome' => "v#{indice}")) }

      post vigias, params: corpo, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(Autonomia::Guide::Vigia.where(account: account).count).to eq(20)
    end

    it 'agente comum não lê nem cria', :aggregate_failures do
      get vigias, headers: agente.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      post vigias, params: corpo, headers: agente.create_new_auth_token, as: :json
      expect(Autonomia::Guide::Vigia.count).to eq(0)
    end

    it 'vigia de outra conta é 404' do
      outra = create(:account)
      vigia = Autonomia::Guide::Vigia.create!(corpo.deep_stringify_keys.merge('account' => outra))

      get "#{vigias}/#{vigia.id}", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end

    it 'conta sem o Guia não tem vigia nenhuma' do
      allow(Autonomia::Guide::Seed).to receive(:eligible?).and_return(false)

      get vigias, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'avisos' do
    it 'lista só os da pessoa, filtra por estado e conta os novos', :aggregate_failures do
      novo = aviso!(admin)
      aviso!(admin, estado: 'visto')
      aviso!(outro_admin)

      get avisos, params: { estado: 'novo' }, headers: admin.create_new_auth_token

      expect(response.parsed_body['avisos'].pluck('id')).to eq([novo.id])
      expect(response.parsed_body['novos']).to eq(1)
    end

    it 'marca como visto' do
      aviso = aviso!(admin)

      patch "#{avisos}/#{aviso.id}", params: { estado: 'visto' }, headers: admin.create_new_auth_token, as: :json

      expect(aviso.reload.estado).to eq('visto')
    end

    it 'aviso de outra pessoa é 404, igual a um que não existe', :aggregate_failures do
      dele = aviso!(outro_admin)

      patch "#{avisos}/#{dele.id}", params: { estado: 'visto' }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
      expect(dele.reload.estado).to eq('novo')
    end

    it 'só aceita novo ou visto', :aggregate_failures do
      aviso = aviso!(admin)

      patch "#{avisos}/#{aviso.id}", params: { estado: 'resumido' }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(aviso.reload.estado).to eq('novo')
    end

    it 'agente comum não recebe aviso' do
      get avisos, headers: agente.create_new_auth_token

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'vigias padrão' do
    let(:chat) { "/api/v1/accounts/#{account.id}/autonomia/guide/chat" }
    let(:atual) { "/api/v1/accounts/#{account.id}/autonomia/guide/conversas/atual" }

    def perguntar(quem) = post(chat, params: { message: 'oi' }, headers: quem.create_new_auth_token, as: :json)

    it 'a primeira pergunta de um administrador planta as vigias padrão, uma vez só', :aggregate_failures do
      2.times { perguntar(admin) }

      plantadas = Autonomia::Guide::Vigia.where(account: account)
      expect(plantadas.pluck(:nome)).to match_array(Autonomia::Guide::VigiasPadrao.todas.pluck('nome'))
      expect(plantadas.pluck(:origem, :criado_por_id).uniq).to eq([['padrao', admin.id]])
    end

    # Conta do primeiro plantio (#935, só a marca): recebe a vigia padrão que chegou depois, e só ela.
    it 'conta antiga recebe só a vigia padrão nova', :aggregate_failures do
      account.update_columns(internal_attributes: { 'guia_vigias_padrao_em' => 1.day.ago.iso8601 }) # rubocop:disable Rails/SkipsModelValidations

      perguntar(admin)

      novas = Autonomia::Guide::VigiasPadrao.todas.select { |dados| dados['nova_em'] }.pluck('nome')
      expect(novas).not_to be_empty
      expect(Autonomia::Guide::Vigia.where(account: account).pluck(:nome)).to match_array(novas)
    end

    it 'apagada, a vigia padrão não volta na próxima pergunta' do
      perguntar(admin)
      Autonomia::Guide::Vigia.where(account: account).destroy_all

      perguntar(admin)

      expect(Autonomia::Guide::Vigia.where(account: account)).to be_empty
    end

    it 'agente comum perguntando não planta nada' do
      perguntar(agente)

      expect(Autonomia::Guide::Vigia.where(account: account)).to be_empty
    end

    it 'abrir o Guia (GET) não escreve nada' do
      get atual, headers: admin.create_new_auth_token, as: :json

      expect(Autonomia::Guide::Vigia.where(account: account)).to be_empty
    end
  end
end
