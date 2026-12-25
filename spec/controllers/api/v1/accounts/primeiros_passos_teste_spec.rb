require 'rails_helper'

# #4087 (5.7): o "oi" que o agente responde antes de ser ligado, do jeito que a tela vê.
RSpec.describe 'Primeiros passos: a primeira resposta', type: :request do
  let(:account) { create(:account, name: 'Pneus Sul', locale: 'pt_BR') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:canal) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:inbox) { canal.inbox }
  let(:base) { "/api/v1/accounts/#{account.id}/primeiros_passos/teste" }
  let(:conversa) { create(:conversation, account: account, inbox: inbox) }
  let(:agente) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Duda', agent_type: 'custom', mode: :manual, status: :draft, enabled: false,
                                     instruction: 'Você é a Duda.', config: { 'primeiros_passos' => true })
  end

  around { |exemplo| with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true') { exemplo.run } }

  before do
    agente
    account.update!(internal_attributes: { 'autonomia_agents_enabled' => true })
    account.enable_features!('primeiros_passos_conversados')
    create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'chave-de-teste')
  end

  def chamar(verbo, caminho = base, quem: admin, **params)
    process(verbo, "#{caminho}?inbox_id=#{inbox.id}", params: params, headers: quem.create_new_auth_token, as: :json)
    response.parsed_body
  end

  def chega(conteudo)
    create(:message, account: account, inbox: inbox, conversation: conversa, message_type: :incoming, content: conteudo)
  end

  def responde(conteudo)
    create(:message, account: account, inbox: inbox, conversation: conversa, message_type: :outgoing, content: conteudo,
                     sender: conversa.reload.ai_assignee)
  end

  it 'não existe sem a flag nem para quem não é administrador' do
    chamar(:get, quem: create(:user, account: account, role: :agent))
    expect(response).to have_http_status(:not_found)

    account.disable_features!('primeiros_passos_conversados')
    chamar(:post)
    expect(response).to have_http_status(:not_found)
  end

  it 'espera o oi com o link pronto, e segue quando o agente responde' do
    esperando = chamar(:post)
    expect(esperando).to include('situacao' => 'esperando', 'outras' => [], 'guia_manda' => false, 'numero' => canal.phone_number)
    expect(esperando['link']).to start_with("https://wa.me/#{canal.phone_number.delete('+')}?text=Oi")

    mensagem = chega(CGI.unescape(esperando['link'].split('?text=').last))
    Autonomia::Agents::Operate::ReplyJob.perform_now(conversa.id, mensagem.id)
    expect(chamar(:get)).to include('situacao' => 'respondendo', 'pelo_toque' => false)

    responde('Oi! Aqui é a Duda.')
    respondeu = chamar(:get)
    expect(respondeu).to include('situacao' => 'respondeu', 'segundos' => 1)
    expect(respondeu['falas'].last).to eq('texto' => 'Oi! Aqui é a Duda.', 'do_agente' => true)
  end

  it 'quem volta sabe em que caixa ficou o teste' do
    chamar(:post)
    get "/api/v1/accounts/#{account.id}/primeiros_passos", headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['caixa_do_teste']).to eq(inbox.id)
  end

  it 'a resposta que o WhatsApp não entregou não conta, e a tela sabe qual reenviar' do
    mensagem = chega(CGI.unescape(chamar(:post)['link'].split('?text=').last))
    Autonomia::Agents::Operate::ReplyJob.perform_now(conversa.id, mensagem.id)
    resposta = responde('Oi! Aqui é a Duda.')
    resposta.update!(status: :failed)
    expect(chamar(:get)).to include('situacao' => 'respondendo', 'nao_sairam' => [resposta.id])

    resposta.update!(status: :sent)
    expect(chamar(:get)).to include('situacao' => 'respondeu', 'nao_sairam' => [])
  end

  it 'sem saber se a resposta saiu, a tela não a reenvia sozinha nem diz que funcionou' do
    mensagem = chega(CGI.unescape(chamar(:post)['link'].split('?text=').last))
    Autonomia::Agents::Operate::ReplyJob.perform_now(conversa.id, mensagem.id)
    resposta = responde('Oi! Aqui é a Duda.')

    [{ WhatsappHybrid::WebTransport::OUTCOME_KEY => 'uncertain' }, { Waha::NotaDeEnvio::MARCA => true }].each do |duvida|
      resposta.update!(status: :failed, content_attributes: duvida)
      expect(chamar(:get)).to include('situacao' => 'respondendo', 'nao_sairam' => [], 'na_duvida' => [resposta.id])
    end
  end

  it 'sem IA na conta, não espera por uma resposta que não vem: pede a chave' do
    InstallationConfig.where(name: 'CAPTAIN_OPEN_AI_API_KEY').destroy_all

    expect(chamar(:post)).to eq('situacao' => 'chave', 'falta' => nil, 'limite' => true)
  end

  it 'agente ligado em outra caixa não quer dizer que esta atende' do
    outra = create(:inbox, account: account)
    Autonomia::Agents::Operate::InboxConnector.new(agent: agente, inbox: outra, ativar: true).perform(connect: true)

    expect(chamar(:post)).to eq('situacao' => 'sem_teste')
  end

  it 'muitas mensagens antes da resposta: ela aparece, e a da equipe não passa por ele' do
    texto = CGI.unescape(chamar(:post)['link'].split('?text=').last)
    mensagem = chega(texto)
    Autonomia::Agents::Operate::ReplyJob.perform_now(conversa.id, mensagem.id)
    7.times { |vez| chega("Mais uma #{vez}") }
    create(:message, account: account, inbox: inbox, conversation: conversa, message_type: :outgoing, content: 'Aqui é a Ana', sender: admin)
    expect(chamar(:get)['situacao']).to eq('respondendo')

    responde('Oi! Aqui é a Duda.')
    expect(chamar(:get)['falas'].pluck('texto')).to eq(['Mais uma 6', 'Oi! Aqui é a Duda.'])
  end

  it 'a demora: o Guia não tira a conversa de quem assumiu, e ela sim' do
    mensagem = chega(CGI.unescape(chamar(:post)['link'].split('?text=').last))
    Autonomia::Agents::Operate::ReplyJob.perform_now(conversa.id, mensagem.id)
    conversa.reload.update!(assignee: admin)

    chamar(:post, "#{base}/tentar", sozinho: true)
    expect(conversa.reload.assignee).to eq(admin)

    chamar(:post, "#{base}/tentar")
    expect(conversa.reload.assignee).to be_nil
  end

  it 'mostra quem escreveu outra coisa; ela diz que é o teste, e pode desfazer' do
    chamar(:post)
    mensagem = chega('Bom dia, tudo bem?')

    expect(chamar(:get)['outras'].sole).to include('id' => conversa.id, 'nome' => conversa.contact.name, 'comeco' => 'Bom dia, tudo bem?')
    expect { chamar(:patch, conversa: conversa.id) }
      .to have_enqueued_job(Autonomia::Agents::Operate::ReplyJob).with(conversa.id, mensagem.id)
    expect(response.parsed_body).to include('situacao' => 'respondendo', 'pelo_toque' => true)

    expect(chamar(:patch)).to include('situacao' => 'esperando', 'outras' => [])
    expect(conversa.reload.ai_assignee).to be_nil
  end

  it 'não escolhe conversa de outra conta nem de antes do teste' do
    antiga = chega('Oi de ontem')
    antiga.update_columns(created_at: 1.day.ago) # rubocop:disable Rails/SkipsModelValidations
    chamar(:post)

    expect(chamar(:patch, conversa: conversa.id)['situacao']).to eq('esperando')
    expect(chamar(:patch, conversa: create(:conversation).id)['situacao']).to eq('esperando')
  end

  it 'só liga com a chave da conta' do
    chamar(:post)
    expect(chamar(:post, "#{base}/ligar")).to include('motivo' => 'falta_chave')
    expect(agente.reload).to be_draft

    resolvedor = instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'x', source: :hook }, configured?: true)
    allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(resolvedor)
    expect(chamar(:post, "#{base}/ligar")).to eq('situacao' => 'ligado', 'motivo' => nil)
    expect(agente.reload).to be_atende_cliente
  end

  it 'com a caixa do Guia configurada, ele manda o oi uma vez' do
    guia = create(:channel_api).inbox
    chamar(:post)
    expect(chamar(:post, "#{base}/mandar")['mandou']).to be(false)

    with_modified_env(GUIA_OI_INBOX_ID: guia.id.to_s) do
      expect(chamar(:get)['guia_manda']).to be(true)
      2.times { expect(chamar(:post, "#{base}/mandar")['mandou']).to be(true) }
    end
    expect(guia.messages.outgoing.sole.content).to include('Pneus Sul')
    expect(guia.contacts.sole.phone_number).to eq(canal.phone_number)
  end
end
