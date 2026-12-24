require 'rails_helper'

# A conversa por voz com o Guia (#4086) pela API: abrir, dar sinal de vida, encerrar e o isolamento.
RSpec.describe 'Guia da Plataforma — conversa por voz', type: :request do
  let(:account) { create(:account) }
  let(:dona) { create(:user, account: account, role: :agent) }
  let(:outra) { create(:user, account: account, role: :administrator) }
  let(:rota) { "/api/v1/accounts/#{account.id}/autonomia/guide/voz" }
  let(:live) { instance_double(Autonomia::Guide::Voz::SessaoLive) }

  before do
    account.enable_features!('guia_por_voz')
    allow(Autonomia::Guide::Seed).to receive(:eligible?).and_return(true)
    allow(Autonomia::Guide::Voz::SessaoLive).to receive(:new).and_return(live)
    allow(live).to receive(:abrir) do
      Autonomia::Guide::Voz::SessaoLive::Aberta.new(id: SecureRandom.uuid, sdp: 'volta', origem_da_chave: :hook)
    end
  end

  def abrir(pessoa = dona, **params)
    post rota, params: { sdp: 'oferta' }.merge(params), headers: pessoa.create_new_auth_token, as: :json
    # A recusa vem sem corpo.
    response.parsed_body['id'] if response.status == 201
  end

  def sessao(id) = Autonomia::Guide::SessaoDeVoz.find(id)

  it 'abre e devolve a resposta do WebRTC', :aggregate_failures do
    id = abrir

    expect(response).to have_http_status(:created)
    expect(response.parsed_body).to include('sdp' => 'volta', 'batimento' => 15)
    expect(sessao(id)).to have_attributes(user_id: dona.id, status: 'aberta', origem_da_chave: 'hook')
  end

  it 'a nova assume o lugar da antiga, que se encerra', :aggregate_failures do
    antiga = abrir
    nova = nil

    expect { nova = abrir }.to have_enqueued_job(Autonomia::Guide::EncerrarVozJob).with(antiga)
    expect(sessao(antiga)).to have_attributes(status: 'encerrando', motivo: 'substituida')
    expect(sessao(nova).status).to eq('aberta')
    patch "#{rota}/#{antiga}", headers: dona.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
  end

  it 'continua a conversa escrita da pessoa, e nunca a de outra', :aggregate_failures do
    minha = Autonomia::Guide::Conversa.create!(account: account, user: dona, titulo: 'Funil')
    alheia = Autonomia::Guide::Conversa.create!(account: account, user: outra, titulo: 'Outra')

    expect(sessao(abrir(conversa_id: minha.id)).conversation_id).to eq(minha.id)
    expect(sessao(abrir(conversa_id: alheia.id)).conversation_id).to be_nil
    expect(live).to have_received(:abrir).with(hash_including(historico: [])).twice
  end

  it 'abre sem a conversa que foi apagada em outra aba', :aggregate_failures do
    apagada = Autonomia::Guide::Conversa.create!(account: account, user: dona, titulo: 'Funil')
    apagada.destroy!

    expect(sessao(abrir(conversa_id: apagada.id)).conversation_id).to be_nil
    expect(response).to have_http_status(:created)
  end

  it 'o sinal de vida renova o prazo e guarda a conversa que nasceu no meio', :aggregate_failures do
    id = abrir
    sessao(id).update!(batimento_em: 50.seconds.ago)
    conversa = Autonomia::Guide::Conversa.create!(account: account, user: dona, titulo: 'Funil')
    patch "#{rota}/#{id}", params: { conversa_id: conversa.id }, headers: dona.create_new_auth_token, as: :json

    expect(response).to have_http_status(:no_content)
    expect(sessao(id).batimento_em).to be > 5.seconds.ago
    expect(sessao(id).conversation_id).to eq(conversa.id)
  end

  it 'encerra uma vez só', :aggregate_failures do
    id = abrir

    expect { delete "#{rota}/#{id}", headers: dona.create_new_auth_token }.to have_enqueued_job(Autonomia::Guide::EncerrarVozJob).with(id)
    expect { delete "#{rota}/#{id}", headers: dona.create_new_auth_token }.not_to have_enqueued_job(Autonomia::Guide::EncerrarVozJob)
    expect(response).to have_http_status(:no_content)
  end

  it 'responde 404 para outra pessoa, mesmo administradora', :aggregate_failures do
    id = abrir
    patch "#{rota}/#{id}", headers: outra.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
    delete "#{rota}/#{id}", headers: outra.create_new_auth_token
    expect(response).to have_http_status(:not_found)
    expect(sessao(id).status).to eq('aberta')
  end

  it 'encerra a voz de quem sai da conta', :aggregate_failures do
    id = abrir

    expect { account.account_users.find_by(user: dona).destroy! }.to have_enqueued_job(Autonomia::Guide::EncerrarVozJob).with(id)
    expect(sessao(id).motivo).to eq('saiu_da_conta')
  end

  it 'não entrega a voz a quem saiu da conta enquanto ela abria', :aggregate_failures do
    conversa = Autonomia::Guide::Conversa.create!(account: account, user: dona, titulo: 'Funil')
    allow(live).to receive(:abrir) do
      account.account_users.find_by(user: dona).destroy!
      Autonomia::Guide::Voz::SessaoLive::Aberta.new(id: 'live_9', sdp: 'volta', origem_da_chave: :hook)
    end

    expect { abrir(conversa_id: conversa.id) }.to have_enqueued_job(Autonomia::Guide::EncerrarVozJob).once
    expect(response).to have_http_status(:service_unavailable)
    expect(Autonomia::Guide::SessaoDeVoz.find_by(sessao_id: 'live_9')).to have_attributes(status: 'encerrando', motivo: 'saiu_da_conta')
  end

  it 'abre mesmo que a conversa escrita tenha sido apagada nesse meio-tempo', :aggregate_failures do
    conversa = Autonomia::Guide::Conversa.create!(account: account, user: dona, titulo: 'Funil')
    allow(live).to receive(:abrir) do
      conversa.delete
      Autonomia::Guide::Voz::SessaoLive::Aberta.new(id: 'live_9', sdp: 'volta', origem_da_chave: :hook)
    end
    id = abrir(conversa_id: conversa.id)

    expect(response).to have_http_status(:created)
    expect(sessao(id).conversation_id).to be_nil
  end

  it 'tenta de novo quando o banco desfaz a gravação para outra passar', :aggregate_failures do
    vezes = 0
    allow(Autonomia::Guide::SessaoDeVoz).to receive(:transaction).and_wrap_original do |original, *args, **opcoes, &bloco|
      raise ActiveRecord::Deadlocked if (vezes += 1) == 1

      original.call(*args, **opcoes, &bloco)
    end
    id = abrir

    expect(response).to have_http_status(:created)
    expect(sessao(id).status).to eq('aberta')
  end

  it 'responde 503 quando a OpenAI não abre, para a tela seguir por escrito', :aggregate_failures do
    allow(live).to receive(:abrir).and_raise(Autonomia::Guide::Voz::SessaoLive::Falhou, 'http_429')

    expect { abrir }.not_to change(Autonomia::Guide::SessaoDeVoz, :count)
    expect(response).to have_http_status(:service_unavailable)
  end

  it 'não existe com a função desligada na conta' do
    account.disable_features!('guia_por_voz')
    abrir

    expect(response).to have_http_status(:not_found)
  end
end
