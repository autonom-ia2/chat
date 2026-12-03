require 'rails_helper'

# #3325 — a verificação de origem no canal com o conector do WAHA, do jeito que a mensagem sai de verdade: criada por cada
# caminho, passando pelo evento e pelo webhook da caixa. Só a última parte (a chamada ao conector) é simulada.
describe Waha::VerificacaoDeOrigem do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:atendente) { create(:user, account: account, role: :administrator) }
  let(:base) { 'https://waha.example' }
  let(:canal) do
    create(:channel_api, account: account, webhook_url: "#{base}/webhooks/chatwoot/s1/app1",
                         additional_attributes: { 'provider' => 'waha', 'session' => 's1' })
  end
  let(:caixa) { canal.inbox }
  let(:conversa) { create(:conversation, account: account, inbox: caixa) }
  let(:integracao) do
    create(:contact, account: account, name: 'Integração WhatsApp', identifier: Waha::IntegracaoDoConector::IDENTIFIER,
                     custom_attributes: { 'waha_whatsapp_chat_id' => Waha::IntegracaoDoConector::IDENTIFIER })
  end
  let(:conversa_tecnica) { create(:conversation, account: account, inbox: caixa, contact: integracao) }
  let(:comum) { 'Olá, tudo bem?' }
  let(:reservado) { "#{Waha::Config.internal_prefix}exemplo" }
  let(:motivo_do_texto) { I18n.t('waha.verificacao_de_origem.texto_reservado', locale: :pt_BR) }
  let(:motivo_da_conversa) { I18n.t('waha.verificacao_de_origem.conversa_tecnica', locale: :pt_BR) }
  let(:saidas) { [] }

  around do |example|
    with_modified_env(WAHA_API_URL: base, WAHA_PUBLIC_URL: nil, WAHA_CHATWOOT_COMMAND_PREFIX: nil) { example.run }
  end

  before do
    allow(Webhooks::Trigger).to receive(:execute) { |url, payload, tipo, **| saidas << { url: url, tipo: tipo.to_s, payload: payload } }
  end

  after { Current.reset }

  def entregar(&)
    perform_enqueued_jobs(only: [EventDispatcherJob, WebhookJob, AgentBots::WebhookJob], &)
  end

  def construir(autor, conteudo, conversa_alvo: conversa, **params)
    Messages::MessageBuilder.new(autor, conversa_alvo, { content: conteudo, private: false, **params }).perform
  end

  # Só os eventos de mensagem (a criação da conversa também vai ao webhook da caixa), para qualquer endereço.
  def mensagens_que_sairam
    saidas.select { |saida| saida[:payload][:event].start_with?('message_') }
  end

  def textos_que_sairam(evento = 'message_created')
    mensagens_que_sairam.select { |saida| saida[:payload][:event] == evento }.map { |saida| saida[:payload][:content] }
  end

  def ultima(conversa_alvo = conversa)
    conversa_alvo.messages.reorder(id: :desc).first
  end

  def api(metodo, caminho, **params)
    send(metodo, "/api/v1/accounts/#{account.id}/#{caminho}", params: params, headers: atendente.create_new_auth_token, as: :json)
  end

  # Cada caminho por onde uma mensagem chega à caixa.
  caminhos = {
    'pessoa' => ->(texto) { construir(atendente, texto) },
    'robô' => ->(texto) { construir(create(:agent_bot, account: account), texto) },
    'automação' => lambda { |texto|
      regra = create(:automation_rule, account: account, actions: [{ action_name: 'send_message', action_params: [texto] }])
      AutomationRules::ActionService.new(regra, account, conversa).perform
    },
    'macro' => lambda { |texto|
      macro = create(:macro, account: account, actions: [{ action_name: 'send_message', action_params: [texto] }])
      Macros::ExecutionService.new(macro, conversa, atendente).perform
    },
    'mensagem automática da caixa' => lambda { |texto|
      caixa.update!(greeting_enabled: true, greeting_message: texto)
      MessageTemplates::Template::Greeting.new(conversation: conversa).perform
    },
    'campanha' => lambda { |texto|
      conversa.messages.create!(account: account, inbox: caixa, message_type: :outgoing, content: texto,
                                additional_attributes: { 'whatsapp_api_campaign_id' => 1 })
    },
    'envio do sistema, sem autor' => ->(texto) { construir(nil, texto) }
  }

  caminhos.each do |nome, enviar|
    it "#{nome}: mensagem comum sai uma vez, igual, e não vira falha" do
      entregar { instance_exec(comum, &enviar) }

      expect(textos_que_sairam).to eq([comum])
      expect(ultima).to have_attributes(content: comum, status: 'sent')
    end

    it "#{nome}: texto reservado não sai e aparece como não enviado, com o motivo" do
      entregar { instance_exec(reservado, &enviar) }

      expect(mensagens_que_sairam).to eq([])
      expect(ultima).to have_attributes(content: reservado, status: 'failed', external_error: motivo_do_texto)
    end
  end

  describe 'pela API', type: :request do
    it 'a mensagem comum sai e o texto reservado não, com qualquer atributo no pedido' do
      entregar do
        api(:post, "conversations/#{conversa.display_id}/messages", content: comum)
        api(:post, "conversations/#{conversa.display_id}/messages",
            content: reservado, content_attributes: { operacao_interna: true, deleted: 0, external_echo: 0 },
            additional_attributes: { operacao_interna: true }, source_id: 'x')
      end

      expect(response).to have_http_status(:success)
      expect(textos_que_sairam).to eq([comum])
      expect(ultima).to have_attributes(status: 'failed', external_error: motivo_do_texto)
    end

    it 'a conversa criada já com mensagem passa pela mesma verificação' do
      contato = create(:contact, account: account, phone_number: '+5511900000001')
      entregar { api(:post, 'conversations', inbox_id: caixa.id, contact_id: contato.id, message: { content: reservado }) }

      expect(response).to have_http_status(:success)
      expect(textos_que_sairam).to eq([])
      expect(ultima(contato.conversations.sole)).to have_attributes(status: 'failed', external_error: motivo_do_texto)
    end

    it 'o reenvio da recusada é recusado de novo, e a mensagem volta a aparecer como não enviada' do
      entregar { construir(atendente, reservado) }
      message = ultima
      entregar { api(:post, "conversations/#{conversa.display_id}/messages/#{message.id}/retry") }

      expect(response).to have_http_status(:success)
      expect(textos_que_sairam('message_updated')).to eq([])
      expect(message.reload).to have_attributes(status: 'failed', external_error: motivo_do_texto)
    end

    it 'a atualização de estado pela API também é verificada, e a da mensagem comum segue igual' do
      recusada = nil
      normal = nil
      entregar do
        recusada = construir(atendente, reservado)
        normal = construir(atendente, comum)
        [recusada, normal].each do |message|
          api(:patch, "conversations/#{conversa.display_id}/messages/#{message.id}", status: 'failed', external_error: 'erro do canal')
        end
      end

      expect(textos_que_sairam('message_updated')).to eq([comum])
      expect(normal.reload).to have_attributes(status: 'failed', external_error: 'erro do canal')
    end
  end

  describe 'conversa técnica do conector' do
    it 'o que se escreve nela não sai, com o motivo dela' do
      entregar { construir(atendente, comum, conversa_alvo: conversa_tecnica) }

      expect(textos_que_sairam).to eq([])
      expect(ultima(conversa_tecnica)).to have_attributes(status: 'failed', external_error: motivo_da_conversa)
    end

    it 'vale o chat que o conector lê no contato, em qualquer um dos campos' do
      Waha::OperacaoInterna::CHAVES_DO_CHAT.each do |campo|
        contato = create(:contact, account: account, custom_attributes: { campo => Waha::IntegracaoDoConector::IDENTIFIER })
        alvo = create(:conversation, account: account, inbox: caixa, contact: contato)
        entregar { construir(atendente, comum, conversa_alvo: alvo) }

        expect(ultima(alvo)).to be_failed
      end
      expect(textos_que_sairam).to eq([])
    end

    it 'a nota interna e o aviso do conector seguem como hoje' do
      entregar do
        construir(atendente, comum, conversa_alvo: conversa_tecnica, private: true)
        construir(atendente, comum, conversa_alvo: conversa_tecnica, message_type: 'incoming')
      end

      expect(textos_que_sairam).to eq([comum, comum])
      expect(conversa_tecnica.messages.pluck(:status).uniq).to eq(['sent'])
    end

    it 'apagar uma mensagem antiga dela não a transforma em falha' do
      antiga = construir(atendente, comum, conversa_alvo: conversa_tecnica)
      entregar { antiga.update!(content: 'apagada', content_attributes: { deleted: true }) }

      expect(antiga.reload).to be_sent
    end
  end

  describe 'o que continua igual com o mesmo começo de texto' do
    it 'mensagem recebida, nota interna e mensagem enviada pelo celular' do
      entregar do
        construir(atendente, reservado, message_type: 'incoming')
        construir(atendente, reservado, private: true)
        construir(atendente, reservado, content_attributes: { external_echo: true })
      end

      expect(textos_que_sairam).to eq([reservado] * 3)
      expect(conversa.messages.pluck(:status).uniq).to eq(['sent'])
    end

    it 'só vale o começo exato do texto' do
      parecidos = [" #{reservado}", reservado.upcase, "veja #{reservado}"]
      entregar { parecidos.each { |texto| construir(atendente, texto) } }

      expect(textos_que_sairam).to eq(parecidos)
    end

    it 'a entregue ou lida não vira falha quando é atualizada, e a atualização não sai' do
      message = construir(atendente, comum)
      message.update!(content: reservado, status: :delivered)
      entregar { message.update!(status: :read) }

      expect(message.reload).to be_read
      expect(textos_que_sairam('message_updated')).to eq([])
    end

    it 'caixa API que não é do WAHA' do
      outra = create(:channel_api, account: account, webhook_url: 'https://outro.example/webhook').inbox
      alvo = create(:conversation, account: account, inbox: outra)
      entregar { construir(atendente, reservado, conversa_alvo: alvo) }

      expect(textos_que_sairam).to eq([reservado])
      expect(ultima(alvo)).to be_sent
    end

    it 'webhook da conta para um endereço que não é o do motor' do
      create(:webhook, account: account, url: 'https://cliente.example/hook', subscriptions: ['message_created'])
      entregar { construir(atendente, reservado) }

      expect(mensagens_que_sairam.map { |saida| [saida[:url], saida[:payload][:content]] }).to eq([['https://cliente.example/hook', reservado]])
    end
  end

  describe 'endereço do motor fora da caixa WAHA' do
    it 'caixa API com o endereço do motor é verificada, escrito de qualquer jeito' do
      outra = create(:channel_api, account: account, webhook_url: 'https://WAHA.example./webhooks/chatwoot/s1/app1').inbox
      alvo = create(:conversation, account: account, inbox: outra)
      entregar { construir(atendente, reservado, conversa_alvo: alvo) }

      expect(mensagens_que_sairam).to eq([])
      expect(ultima(alvo)).to be_failed
    end

    it 'webhook da conta e robô com o endereço do motor são verificados, sem mexer na mensagem de outra caixa' do
      site = create(:inbox, account: account)
      alvo = create(:conversation, account: account, inbox: site)
      create(:webhook, account: account, url: "#{base}/webhooks/chatwoot/s1/app1", subscriptions: ['message_created'])
      create(:agent_bot_inbox, inbox: site, agent_bot: create(:agent_bot, account: account, outgoing_url: "#{base}/webhooks/chatwoot/s1/app1"))
      entregar { construir(atendente, reservado, conversa_alvo: alvo) }

      expect(mensagens_que_sairam).to eq([])
      expect(ultima(alvo)).to be_sent
    end
  end

  describe 'pedido do nosso servidor' do
    def pedir(alvo = conversa_tecnica)
      Waha::OperacaoInterna.pedir!(conversation: alvo, operacao: 'exemplo')
    end

    it 'sai uma vez, na conversa técnica e na de um contato' do
      entregar { [pedir, pedir(conversa)] }

      expect(textos_que_sairam).to eq([reservado, reservado])
      expect([ultima(conversa_tecnica), ultima]).to all(be_sent)
    end

    it 'não se repete quando a mensagem é atualizada ou reenviada, nem vira falha' do
      message = nil
      entregar do
        message = pedir
        message.update!(content_attributes: { external_error: nil })
      end

      expect(textos_que_sairam).to eq([reservado])
      expect(textos_que_sairam('message_updated')).to eq([])
      expect(message.reload).to be_sent
    end

    it 'a autorização é daquela mensagem, e uma cópia do texto não a leva' do
      entregar do
        pedir
        construir(atendente, reservado, conversa_alvo: conversa_tecnica)
      end

      expect(textos_que_sairam).to eq([reservado])
      expect(ultima(conversa_tecnica)).to be_failed
    end

    it 'só existe em caixa WAHA' do
      alvo = create(:conversation, account: account)

      expect { pedir(alvo) }.to raise_error(ArgumentError)
      expect(alvo.messages).to be_empty
    end
  end

  describe 'sem custo para a mensagem comum' do
    it 'é o passo mais externo do envio' do
      ordem = WebhookJob.ancestors

      expect(ordem.index(described_class)).to be < ordem.index(Waha::AgendaNoWebhook)
      expect(ordem.index(described_class)).to be < ordem.index(WebhookJob)
    end

    it 'a recusada não chega ao salvamento do contato nem à leitura da conversa' do
      allow(Waha::AntesDoEnvio).to receive(:em_ordem).and_call_original
      entregar { construir(atendente, reservado) }

      expect(Waha::AntesDoEnvio).not_to have_received(:em_ordem)
    end

    it 'não consulta banco nem Redis' do
      payload = construir(atendente, comum).webhook_data.merge(event: 'message_created')
      allow(Redis::Alfred).to receive(:exists?).and_call_original
      consultas = 0
      contar = ->(*) { consultas += 1 }
      liberada = ActiveSupport::Notifications.subscribed(contar, 'sql.active_record') do
        Waha::VerificacaoDeOrigem::Entrega.new(canal.webhook_url, payload, :api_inbox_webhook).liberada?
      end

      expect(liberada).to be(true)
      expect(consultas).to eq(0)
      expect(Redis::Alfred).not_to have_received(:exists?)
    end
  end

  it 'segue o prefixo configurado no ambiente, e vazio vale o padrão' do
    antigo = "#{Waha::Config::DEFAULT_INTERNAL_PREFIX}exemplo"
    with_modified_env(WAHA_CHATWOOT_COMMAND_PREFIX: '#x ') do
      entregar { [antigo, '#x exemplo'].each { |texto| construir(atendente, texto) } }
    end
    expect(textos_que_sairam).to eq([antigo])

    with_modified_env(WAHA_CHATWOOT_COMMAND_PREFIX: '') { expect(Waha::Config.internal_prefix).to eq(Waha::Config::DEFAULT_INTERNAL_PREFIX) }
  end
end
