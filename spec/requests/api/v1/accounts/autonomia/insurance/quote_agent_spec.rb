require 'rails_helper'

# A PORTA DO AGENTE DE COTAÇÃO.
#
# Um agente que fala com cliente e carrega credencial de portal não se cria por acidente: o gate do
# módulo (feature ligada, conta marcada, administrador) vale aqui igual ao da conexão.
RSpec.describe 'Autonomia Insurance Quote Agent API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:atendente) { create(:user, account: account, role: :agent) }
  let(:base) { "/api/v1/accounts/#{account.id}/autonomia/insurance/quote_agent" }
  let(:dados) do
    { quote_agent: { name: 'Mia', broker_name: 'Corretora Exemplo',
                     business_hours: 'de segunda a sexta, das 09h às 18h', behavior: 'consultivo' } }
  end

  def enable_feature!(enabled: true)
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with('INSURANCE_QUOTING_ENABLED', false).and_return(enabled ? 'true' : 'false')
    Autonomia::Insurance::Config.enable_for!(account) if enabled
  end

  before { enable_test_encryption! }

  describe 'gate e permissão' do
    it 'esconde o recurso quando a feature esta desligada' do
      enable_feature!(enabled: false)
      post base, params: dados, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
      expect(Autonomia::Agents::Agent.count).to eq(0)
    end

    it 'recusa atendente comum' do
      enable_feature!
      post base, params: dados, headers: atendente.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(Autonomia::Agents::Agent.count).to eq(0)
    end
  end

  describe 'GET' do
    before { enable_feature! }

    # `null` é a resposta que faz a tela oferecer "criar" em vez de "abrir".
    it 'responde vazio quando ainda nao existe' do
      get base, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['payload']).to be_nil
    end

    it 'responde o agente e os ramos que ele cota' do
      post base, params: dados, headers: admin.create_new_auth_token, as: :json
      get base, headers: admin.create_new_auth_token, as: :json

      payload = response.parsed_body['payload']
      expect(payload['name']).to eq('Mia')
      expect(payload['agent_type']).to eq('insurance_quote')
      expect(payload['specialists'].map { |s| s['slug'] }).to eq(['cotacao_auto'])
      # #3703: o produto do Aggilizador que cada especialista cota, para a aba Conexão marcar o que o agente cota.
      expect(payload['specialists'].map { |s| s['ramo'] }).to eq(['auto'])
    end

    # A1 (#3709): a aba Cotação diz onde o agente atende a quem só tem `insurance_view`. Vínculo apagado não conta.
    it 'responde os canais em que o agente atende, sem o vínculo apagado' do
      post base, params: dados, headers: admin.create_new_auth_token, as: :json
      agente = Autonomia::Agents::Agent.find_by(account: account, agent_type: 'insurance_quote')
      espelho = create(:agent_bot, account: account)
      vendas = create(:inbox, account: account, name: 'WhatsApp Vendas')
      antigo = create(:inbox, account: account, name: 'Canal antigo')
      Autonomia::Agents::AgentInbox.create!(agent: agente, inbox: vendas, account: account, agent_bot: espelho, papel: 'porta')
      Autonomia::Agents::AgentInbox.create!(agent: agente, inbox: antigo, account: account, agent_bot: espelho, papel: 'porta',
                                            deleted_at: 1.day.ago)

      get base, headers: admin.create_new_auth_token, as: :json

      canais = response.parsed_body['payload']['channels']
      expect(canais).to eq([{ 'id' => vendas.id, 'name' => 'WhatsApp Vendas', 'channel_type' => vendas.channel_type }])
      expect(response.parsed_body['payload']['tem_onde_trabalhar']).to be(true)
    end

    it 'responde lista vazia de canais quando o agente só tem vínculo apagado' do
      post base, params: dados, headers: admin.create_new_auth_token, as: :json
      agente = Autonomia::Agents::Agent.find_by(account: account, agent_type: 'insurance_quote')
      Autonomia::Agents::AgentInbox.create!(agent: agente, inbox: create(:inbox, account: account), account: account,
                                            agent_bot: create(:agent_bot, account: account), papel: 'porta', deleted_at: 1.day.ago)
      get base, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body['payload']['channels']).to eq([])
    end
  end

  describe 'POST' do
    before { enable_feature! }

    it 'cria o agente pronto, com o especialista' do
      # Act
      post base, params: dados, headers: admin.create_new_auth_token, as: :json

      # Assert
      expect(response).to have_http_status(:created)
      agente = Autonomia::Agents::Agent.find_by(account: account, agent_type: 'insurance_quote')
      expect(agente.name).to eq('Mia')
      # Auto, residencial e empresarial nascem juntos (chat#323, #654); fora de auto, o especialista só atende
      # onde a conexão tem o ramo.
      expect(agente.specialists.pluck(:slug)).to eq(%w[cotacao_auto cotacao_residencial cotacao_empresarial])
      expect(agente.instruction).to include('Corretora Exemplo')
    end

    # #1525 — nasce parado e sem canal, como todo agente externo; a tela lê isso para convidar a escolher o canal.
    it 'cria o agente parado e diz que ainda nao tem onde trabalhar' do
      post base, params: dados, headers: admin.create_new_auth_token, as: :json

      agente = Autonomia::Agents::Agent.find_by(account: account, agent_type: 'insurance_quote')
      expect(agente).to have_attributes(status: 'paused', enabled: false)
      payload = response.parsed_body['payload']
      expect(payload).to include('status' => 'paused', 'enabled' => false, 'tem_onde_trabalhar' => false)
    end

    # Clicar duas vezes não é erro do usuário: a tela mostra o que existe, em vez de uma mensagem
    # sobre algo que ela mesma pediu.
    it 'devolve o que existe quando ja ha um agente' do
      post base, params: dados, headers: admin.create_new_auth_token, as: :json
      primeiro = Autonomia::Agents::Agent.last

      post base, params: dados, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body['payload']['id']).to eq(primeiro.id)
      expect(Autonomia::Agents::Agent.count).to eq(1)
    end

    it 'recusa nome vazio dizendo qual campo' do
      post base, params: { quote_agent: dados[:quote_agent].merge(name: '  ') },
                 headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to eq('nome_invalido')
      expect(response.parsed_body['detail']).to include('agente')
    end

    # #3574: sem o corpo `quote_agent`, a recusa diz o que falta, com o código e o campo.
    it 'sem o corpo quote_agent, recusa dizendo o campo' do
      post base, params: {}, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('error' => 'corpo_ausente', 'code' => 'quote_agent', 'campo' => 'quote_agent')
      expect(Autonomia::Agents::Agent.count).to eq(0)
    end

    # O `detail` É O NOME DO CAMPO, NUNCA O VALOR (rodada 7 de #380, P2 do Codex): até 8b9800791f a porta
    # devolvia `detail: '$nomeAgente'` — o que o cliente mandou, de volta para ele. A tela traduz pelo
    # código (`comportamento_invalido`) e não mostra o `detail`; ele serve ao log.
    it 'recusa comportamento que nao existe dizendo o campo, sem ecoar o valor' do
      post base, params: { quote_agent: dados[:quote_agent].merge(behavior: '$nomeAgente') },
                 headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to eq('comportamento_invalido')
      expect(response.parsed_body['detail']).to eq('comportamento')
      expect(response.body).not_to include('$nomeAgente')
      expect(Autonomia::Agents::Agent.count).to eq(0)
    end

    # MARCADOR RESERVADO DENTRO DE UMA ESCOLHA (rodada 6 de #380): a porta responde 422 com o campo e
    # nunca ecoa o valor. Sem a recusa na criação, o horário com `$nomeAgente` levantaria
    # `EscolhasIncompletas` dentro da transação — e este controller não herda o `rescue_from` da área de
    # agentes: 500 sem o nome do campo.
    it 'recusa nome com marcador reservado dizendo qual campo, sem ecoar o valor' do
      post base, params: { quote_agent: dados[:quote_agent].merge(broker_name: '$horarioAtendimento') },
                 headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('error' => 'nome_invalido', 'code' => 'marcador', 'campo' => 'nome_corretora')
      expect(response.parsed_body['detail']).to include('corretora')
      expect(response.body).not_to include('$horarioAtendimento')
      expect(Autonomia::Agents::Agent.count).to eq(0)
    end

    it 'recusa horario com marcador reservado, sem ecoar o valor' do
      post base, params: { quote_agent: dados[:quote_agent].merge(business_hours: 'das 09h às 18h, $nomeAgente') },
                 headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to eq('horario_invalido')
      expect(response.body).not_to include('$nomeAgente')
      expect(Autonomia::Agents::Agent.count).to eq(0)
    end

    # SLUG FORA DO CATÁLOGO NÃO É ERRO DE QUEM CLICOU. A constante de ferramentas apontar para um
    # slug inexistente é bug nosso — quem preencheu o formulário não tem como consertar. Devolver
    # 422 com a mensagem crua culparia o usuário e entregaria o catálogo interno de ferramentas.
    it 'nao devolve o catalogo interno quando a constante aponta para slug inexistente' do
      stub_const('Autonomia::Insurance::QuoteAgent::Builder::TODAS_AS_TOOLS',
                 %w[cotar_seguro slug_que_nao_existe])

      post base, params: dados, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:internal_server_error)
      expect(response.parsed_body['error']).to eq('configuracao_invalida')
      expect(response.body).not_to include('slug_que_nao_existe')
    end

    # Uma conta não enxerga nem cria na outra.
    it 'nao cria na conta de outro' do
      outra = create(:account)
      Autonomia::Insurance::Config.enable_for!(outra)

      post "/api/v1/accounts/#{outra.id}/autonomia/insurance/quote_agent",
           params: dados, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found).or have_http_status(:unauthorized)
      expect(Autonomia::Agents::Agent.where(account: outra)).to be_empty
    end
  end

  # #3518 — criar com os dados novos e alterar depois.
  describe 'POST com a apresentação e os dias da equipe' do
    before { enable_feature! }

    it 'cria com os dias e devolve as escolhas para a tela' do
      dias = [{ day_of_week: 1, open_hour: 9, open_minutes: 0, close_hour: 18, close_minutes: 0 }]
      post base, params: { quote_agent: { name: 'Mia', broker_name: 'Vale', about_broker: 'Desde 1998.', behavior: 'objetivo',
                                          team_hours: dias } },
                 headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:created)
      cotacao = response.parsed_body.dig('payload', 'cotacao')
      expect(cotacao).to include('nome_corretora' => 'Vale', 'sobre_corretora' => 'Desde 1998.', 'comportamento' => 'objetivo')
      expect(cotacao['horario_equipe'].size).to eq(7)
    end

    it 'recusa os dias sem nenhum aberto apontando o campo' do
      post base, params: { quote_agent: dados[:quote_agent].merge(team_hours: [{ day_of_week: 1, closed_all_day: true }]) },
                 headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('error' => 'horario_invalido', 'code' => 'horario_equipe', 'campo' => 'horario_equipe')
    end
  end

  describe 'PATCH' do
    before { enable_feature! }

    it 'sem Lia na conta, 404' do
      patch base, params: { quote_agent: { broker_name: 'Outra' } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end

    it 'troca só o que veio' do
      post base, params: dados, headers: admin.create_new_auth_token, as: :json
      patch base, params: { quote_agent: { about_broker: 'Atendemos todo o Vale.' } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig('payload', 'cotacao'))
        .to include('nome_corretora' => 'Corretora Exemplo', 'sobre_corretora' => 'Atendemos todo o Vale.', 'comportamento' => 'consultivo')
    end

    # #3574: sem o corpo `quote_agent`, a recusa diz o que falta, e nada muda.
    it 'sem o corpo quote_agent, recusa dizendo o campo' do
      post base, params: dados, headers: admin.create_new_auth_token, as: :json
      patch base, params: {}, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('error' => 'corpo_ausente', 'code' => 'quote_agent', 'campo' => 'quote_agent')
    end

    # #3504 PR 4 — as perguntas que a corretora liga, além do mínimo.
    it 'liga perguntas do catálogo sem mexer nos dados da corretora' do
      post base, params: dados, headers: admin.create_new_auth_token, as: :json
      patch base, params: { quote_agent: { questions: { auto: %w[uso] } } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      perguntas = response.parsed_body.dig('payload', 'cotacao', 'perguntas', 'auto')
      expect(perguntas.find { |item| item['id'] == 'uso' }).to include('tirada' => false, 'fixa' => false)
      expect(perguntas.find { |item| item['id'] == 'placa' }).to include('fixa' => true, 'tirada' => false)
      expect(response.parsed_body.dig('payload', 'cotacao', 'nome_corretora')).to eq(dados[:quote_agent][:broker_name])
    end

    it 'recusa pergunta fora do catálogo apontando o campo' do
      post base, params: dados, headers: admin.create_new_auth_token, as: :json
      patch base, params: { quote_agent: { questions: { auto: %w[cor_do_carro] } } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('code' => 'perguntas', 'campo' => 'perguntas')
    end

    it 'desliga todas com a lista vazia' do
      post base, params: dados, headers: admin.create_new_auth_token, as: :json
      patch base, params: { quote_agent: { questions: { auto: %w[uso] } } }, headers: admin.create_new_auth_token, as: :json
      patch base, params: { quote_agent: { questions: { auto: [] } } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      perguntas = response.parsed_body.dig('payload', 'cotacao', 'perguntas', 'auto')
      expect(perguntas.reject { |item| item['fixa'] }.pluck('tirada')).to all(be(true))
      expect(Autonomia::Agents::Agent.last.config.dig('perguntas_da_cotacao', 'auto')).to eq([])
    end

    # A recusa das perguntas não pode deixar os dados da corretora gravados pela metade.
    it 'com dados e perguntas juntos, a pergunta recusada não deixa os dados gravados' do
      post base, params: dados, headers: admin.create_new_auth_token, as: :json
      patch base, params: { quote_agent: { broker_name: 'Outra', questions: { auto: %w[cor_do_carro] } } },
                  headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('campo' => 'perguntas')
      expect(Autonomia::Agents::Agent.last.config.dig('agente_de_cotacao', 'nome_corretora')).to eq('Corretora Exemplo')
    end

    it 'recusa os dias fora do formato, em vez de responder 200 sem mudar nada' do
      post base, params: dados, headers: admin.create_new_auth_token, as: :json
      patch base, params: { quote_agent: { team_hours: 'seg a sex' } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('code' => 'horario_equipe', 'campo' => 'horario_equipe')
    end

    it 'recusa nome da corretora vazio apontando o campo, sem gravar' do
      post base, params: dados, headers: admin.create_new_auth_token, as: :json
      patch base, params: { quote_agent: { broker_name: ' ' } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('error' => 'nome_invalido', 'code' => 'nome_corretora', 'campo' => 'nome_corretora')
      expect(Autonomia::Agents::Agent.last.config.dig('agente_de_cotacao', 'nome_corretora')).to eq('Corretora Exemplo')
    end

    it 'recusa atendente comum' do
      post base, params: dados, headers: admin.create_new_auth_token, as: :json
      patch base, params: { quote_agent: { broker_name: 'Outra' } }, headers: atendente.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized).or have_http_status(:forbidden)
    end

    it 'recusa a função que só vê a Cotação (insurance_view), sem gravar' do
      post base, params: dados, headers: admin.create_new_auth_token, as: :json
      papel = create(:custom_role, account: account, permissions: ['insurance_view'])
      atendente.account_users.find_by(account: account).update!(custom_role: papel)

      get base, headers: atendente.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)

      patch base, params: { quote_agent: { broker_name: 'Outra' } }, headers: atendente.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized).or have_http_status(:forbidden)
      expect(Autonomia::Agents::Agent.last.config.dig('agente_de_cotacao', 'nome_corretora')).to eq('Corretora Exemplo')
    end

    # O horário em texto só vale na criação: na alteração, aceitar e ignorar responderia 200 sem mudar nada.
    it 'recusa o horário em texto apontando o campo do horário, sem gravar' do
      post base, params: dados, headers: admin.create_new_auth_token, as: :json
      patch base, params: { quote_agent: { broker_name: 'Outra', business_hours: 'das 8h às 20h' } },
                  headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('error' => 'horario_invalido', 'campo' => 'horario_equipe')
      expect(Autonomia::Agents::Agent.last.config.dig('agente_de_cotacao', 'nome_corretora')).to eq('Corretora Exemplo')
    end
  end
end
