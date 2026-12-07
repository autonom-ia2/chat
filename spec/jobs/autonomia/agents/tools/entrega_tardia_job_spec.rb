require 'rails_helper'

# O COMPARATIVO QUE NÃO SAIU NO FECHO SAI DEPOIS (#3478). Em 07/12/2026 três de doze cotações da semana fecharam
# com os preços guardados e sem o PDF: o gerador do portal falhou na hora do fecho, e ninguém pedia de novo. O
# encerramento agenda o `EntregaTardiaJob`, que pede o arquivo minutos depois e o publica quando sai.
#
# Roda sobre uma execução da ferramenta de cotação DE VERDADE, com o conector `mock`, e o que se lê na conversa é o
# que o cliente leria: o PDF como anexo, sem legenda, uma vez só.
RSpec.describe Autonomia::Agents::Tools::EntregaTardiaJob, type: :job do
  let(:account) do
    create(:account, internal_attributes: { 'autonomia_agents_enabled' => true, 'autonomia_insurance_enabled' => true })
  end
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: nil) }
  let(:agent_bot) { create(:agent_bot, account: account) }
  let(:agent) do
    Autonomia::Agents::Agent.create!(account: account, name: 'Bot', agent_type: 'custom',
                                     status: :active, enabled: true, instruction: 'Atenda o cliente.')
  end
  let(:agent_inbox) do
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: agent_bot)
  end
  let(:cotacao) { Autonomia::Agents::Tools::Native::InsuranceQuote }
  let(:url) { 'https://exemplo.test/comparativo-mock.pdf' }
  let(:pdf) { "%PDF-1.4\n1 0 obj\n<<>>\nendobj\n%%EOF\n" }
  let(:portal) { Autonomia::Insurance::Connector::Mock.new }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', INSURANCE_QUOTING_ENABLED: 'true',
                      INSURANCE_CONNECTOR_MODE: 'mock') { example.run }
  end

  before do
    enable_test_encryption!
    record = Autonomia::Insurance::Connection.create!(account: account, username: 'c@x.com', password: 'segredo')
    record.update!(status: 'ready')
    record.store_session!({ 'multicalculoToken' => 'multi' }, expires_at: 3.hours.from_now)
    register_async_tool(cotacao)
    allow(Autonomia::Insurance::Connector).to receive(:client).and_return(portal)
    allow(Resolv).to receive(:getaddresses).and_call_original
    allow(Resolv).to receive(:getaddresses).with('exemplo.test').and_return(['93.184.216.34'])
    portal_fora
  end

  def portal_fora
    allow(portal).to receive(:quote_proposal).and_raise(Autonomia::Insurance::Connector::Error.new(:validation, 'portal'))
  end

  def portal_gera
    allow(portal).to receive(:quote_proposal).and_return('quote_id' => 'mock-1:1', 'url' => url)
    stub_request(:get, url).to_return(status: 200, body: pdf, headers: { 'Content-Type' => 'application/pdf' })
  end

  def bot_messages
    conversation.messages.reload.where(sender_type: 'AgentBot').order(:id)
  end

  # A execução com preço EMITIDO e nenhum aceito, e o prazo vencido: o que o cliente tem é "os valores estão comigo".
  def cotacao_com_preco_guardado_e_prazo_vencido
    run = Autonomia::Agents::ToolRun.open!(agent: agent, slug: cotacao.slug,
                                           arguments: { 'produto' => 'auto', 'vehicle' => { 'plate' => 'ABC1D23' } },
                                           scope: { conversation_id: conversation.id, agent_inbox_id: agent_inbox.id })
    run.promote!(expected_chunks: 0, notify_customer: false, expires_at: 1.minute.ago)
    run.record_attempt!(handle: { Autonomia::Agents::Tools::AsyncRunJob::SUBMITTED_KEY => true, 'quote_id' => 'mock-1:1',
                                  cotacao::DELIVERED_KEY => ['8'], 'produto' => 'auto', cotacao::PRECO_LEGADO_KEY => false })
    run
  end

  describe 'o encerramento' do
    it 'fecha com valores guardados e agenda a nova tentativa do PDF' do
      run = cotacao_com_preco_guardado_e_prazo_vencido

      Autonomia::Agents::Tools::AsyncRunJob.new.perform(run.id, 5)

      expect(eventos_disparados(run)).to eq(['valores_guardados'])
      expect(run.reload.status).to eq('failed')
      expect(described_class).to have_been_enqueued.with(run.id, 0)
    end
  end

  describe '#perform' do
    let(:run) do
      cotacao_com_preco_guardado_e_prazo_vencido.tap do |linha|
        Autonomia::Agents::Tools::AsyncRunJob.new.perform(linha.id, 5)
      end
    end

    it 'publica o comparativo como anexo, sem legenda, quando o portal gera' do
      portal_gera

      described_class.new.perform(run.id, 0)

      anexo = bot_messages.sole.attachments.sole
      expect(bot_messages.sole.content).to be_nil
      expect(anexo.file.filename.to_s).to eq('Comparativo de seguro, placa ABC1D23.pdf')
      expect(anexo.file).to have_attributes(content_type: 'application/pdf', download: pdf)
    end

    it 'nao manda um segundo PDF quando o primeiro ja foi aceito' do
      portal_gera

      described_class.new.perform(run.id, 0)
      described_class.new.perform(run.id, 1)

      expect(bot_messages.count).to eq(1)
    end

    it 'agenda a tentativa seguinte quando o portal ainda nao gerou' do
      described_class.new.perform(run.id, 0)

      expect(bot_messages).to be_empty
      expect(described_class).to have_been_enqueued.with(run.id, 1)
    end

    it 'para na ultima tentativa, sem agendar outra' do
      described_class.new.perform(run.id, described_class::ESPERAS.size - 1)

      expect(bot_messages).to be_empty
      expect(described_class).not_to have_been_enqueued.with(run.id, described_class::ESPERAS.size)
    end

    it 'nao faz nada com a execucao supersedida por um pedido novo' do
      portal_gera
      run.update_columns(status: 'superseded') # rubocop:disable Rails/SkipsModelValidations

      described_class.new.perform(run.id, 0)

      expect(bot_messages).to be_empty
    end

    it 'nao faz nada quando a execucao nao existe mais' do
      expect { described_class.new.perform(0, 0) }.not_to raise_error
    end
  end
end
