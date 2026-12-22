require 'rails_helper'

# As perguntas prontas do Direct na tela do canal (#4012).
RSpec.describe 'Api::V1::Accounts::Inboxes::InstagramPerguntas', type: :request do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:inbox) { create(:channel_instagram, account: account).inbox }
  let(:cliente) { instance_double(Instagram::PerguntasClient) }
  let(:do_dono) { [{ 'locale' => 'default', 'call_to_actions' => [{ 'question' => 'Onde fica a loja?', 'payload' => 'LOJA' }] }] }
  let(:job) { Instagram::Portas::PublicarPerguntasJob }

  before do
    account.enable_features!('instagram_portas_de_entrada')
    allow(Instagram::PerguntasClient).to receive(:new).and_return(cliente)
    allow(cliente).to receive(:ler).and_return(Meta::AdsGraphClient::Result.new(ok: true, http_code: 200, data: { 'data' => do_dono }))
  end

  def pedir(verbo, acao = nil, user: admin, caixa: inbox, **params)
    endereco = ["/api/v1/accounts/#{account.id}/inboxes/#{caixa.id}/instagram_perguntas", acao].compact.join('/')
    public_send(verbo, endereco, params: params, headers: user.create_new_auth_token, as: :json)
    response.parsed_body
  end

  it 'conferir lê o Instagram; sem agente nem IA, traz as gerais no idioma da conta', :aggregate_failures do
    corpo = pedir(:post, 'conferir')

    expect(response).to have_http_status(:success)
    expect(corpo).to include('leitura' => 'ok', 'estado' => 'rascunho', 'no_instagram' => ['Onde fica a loja?'], 'origem' => 'gerais',
                             'falta_escrever' => false, 'pode_escrever' => false)
    expect(corpo['daqui']).to eq(['Quanto custa?', 'Qual o horário de atendimento?', 'Quero falar com alguém'])
    expect(corpo['agente']).to include('nome' => nil, 'escreve' => false)
  end

  it 'consultar não vai ao Instagram' do
    pedir(:get)

    expect(cliente).not_to have_received(:ler)
  end

  it 'publicar guarda, põe na fila e fica no histórico', :aggregate_failures do
    expect { pedir(:put, perguntas: ['Tem vaga?', '']) }.to have_enqueued_job(job)
    expect(response.parsed_body).to include('estado' => 'publicando', 'daqui' => ['Tem vaga?'], 'origem' => 'dono')
    expect(Audited.audit_class.where(action: 'instagram_ready_questions').sole)
      .to have_attributes(user_id: admin.id, audited_changes: { 'inbox_id' => inbox.id, 'action' => 'publish', 'questions' => 1 })

    expect { pedir(:put, perguntas: ['a' * 81]) }.not_to have_enqueued_job(job)
    expect(response).to have_http_status(:unprocessable_entity)
  end

  it 'ficar com as minhas não escreve no Instagram, e sem nada para escolher diz que não', :aggregate_failures do
    pedir(:post, 'ficar')
    expect(response).to have_http_status(:unprocessable_entity)

    pedir(:post, 'conferir')
    expect { pedir(:post, 'ficar') }.not_to have_enqueued_job(job)
    expect(response.parsed_body).to include('estado' => 'publicada', 'daqui' => ['Onde fica a loja?'])
  end

  it 'tirar só vale quando saíram; senão, diz se vimos que continuam lá', :aggregate_failures do
    create(:instagram_porta, account: account, inbox: inbox, estado: 'publicada', perguntas: ['Onde fica a loja?'])
    allow(cliente).to receive(:apagar).and_return(Meta::AdsGraphClient::Result.new(ok: false, http_code: 500),
                                                  Meta::AdsGraphClient::Result.new(ok: true, http_code: 200))

    expect(pedir(:delete)).to eq('error' => 'continuam')
    expect(response).to have_http_status(:unprocessable_entity)
    expect(pedir(:delete)).to include('estado' => 'retirada', 'daqui' => ['Onde fica a loja?'])
  end

  it 'depois de uma recusa, só tira as que a pessoa viu', :aggregate_failures do
    create(:instagram_porta, account: account, inbox: inbox, estado: 'recusada', perguntas: ['Tem vaga?'])
    allow(cliente).to receive(:apagar).and_return(Meta::AdsGraphClient::Result.new(ok: true, http_code: 200))

    expect(pedir(:delete, vistas: ['Outra?'])).to eq('error' => 'mudaram')
    expect(pedir(:delete, vistas: ['Onde fica a loja?'])).to include('estado' => 'recusada', 'no_instagram' => [], 'daqui' => ['Tem vaga?'])
  end

  it 'escrever outras devolve sem guardar', :aggregate_failures do
    escritor = instance_double(Instagram::Portas::EscreverPerguntas, disponivel?: true)
    allow(Instagram::Portas::EscreverPerguntas).to receive(:new).and_return(escritor)
    allow(escritor).to receive(:call).with(outras_que_nao: ['Tem vaga?']).and_return(['Como eu pago?'])

    expect(pedir(:post, 'escrever', outras_que_nao: ['Tem vaga?'])).to eq('escritas' => ['Como eu pago?'])
    expect(Instagram::Porta.where(inbox: inbox)).to be_empty
  end

  it 'não existe sem a flag, em outro canal ou em caixa de outra conta', :aggregate_failures do
    [create(:inbox, account: account), create(:channel_instagram).inbox].each do |caixa|
      pedir(:get, caixa: caixa)
      expect(response).to have_http_status(:not_found)
    end

    account.disable_features!('instagram_portas_de_entrada')
    pedir(:post, 'conferir')
    expect(response).to have_http_status(:not_found)
  end

  it 'agente comum não publica nem tira', :aggregate_failures do
    agente = create(:user, account: account, role: :agent)
    [[:put, nil], [:delete, nil], [:post, 'ficar'], [:post, 'escrever']].each do |verbo, acao|
      pedir(verbo, acao, user: agente)
      expect(response).to have_http_status(:unauthorized)
    end
  end
end
