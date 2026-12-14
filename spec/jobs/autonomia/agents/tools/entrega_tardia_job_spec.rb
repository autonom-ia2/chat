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

  # Cada pedido ao portal devolve OUTRA URL (medido em 13/09/2026), e com ela outra identidade: é assim que um
  # segundo PDF apareceria na conversa se a identidade do primeiro não ficasse na linha.
  def portal_gera
    urls = %w[https://exemplo.test/comparativo-1.pdf https://exemplo.test/comparativo-2.pdf]
    respostas = urls.map { |endereco| { 'quote_id' => 'mock-1:1', 'url' => endereco } }
    allow(portal).to receive(:quote_proposal).and_return(*respostas)
    urls.each do |endereco|
      stub_request(:get, endereco).to_return(status: 200, body: pdf, headers: { 'Content-Type' => 'application/pdf' })
    end
  end

  # O que o CLIENTE lê: a nota interna que o fecho posta para a equipe (`Tools::NotaInterna`) é privada e fica de fora.
  def bot_messages
    conversation.messages.reload.where(sender_type: 'AgentBot', private: false).order(:id)
  end

  # As notas à equipe com o desfecho do PDF tardio (não a do fecho, que tem a marca só com o id).
  def notas_do_pdf_tardio
    marca = "#{run.id}:#{described_class::MARCA_DA_NOTA}"
    conversation.messages.reload.where(private: true).select do |nota|
      nota.content_attributes.to_h[Autonomia::Agents::Tools::NotaInterna::CHAVE] == marca
    end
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
    it 'fecha com valores guardados, loga o motivo da falha e agenda a nova tentativa do PDF uma vez' do
      run = cotacao_com_preco_guardado_e_prazo_vencido
      allow(Rails.logger).to receive(:warn).and_call_original

      Autonomia::Agents::Tools::AsyncRunJob.new.perform(run.id, 5)

      expect(eventos_disparados(run)).to eq(['valores_guardados'])
      expect(run.reload.status).to eq('failed')
      expect(Rails.logger).to have_received(:warn).with(a_string_including('comparativo falhou', 'motivo=validation'))
      expect(described_class).to have_been_enqueued.with(run.id, 0).exactly(:once)
      # AGENDA ANTES DE DISPARAR: os fatos do fecho leem a marca do agendamento, e o turno do evento pode rodar já.
      fila = enqueued_jobs.map { |job| job[:job] }
      expect(fila.index(described_class)).to be < fila.index(Autonomia::Agents::Operate::EventoJob)
      # O PDF é o principal: com a nova tentativa agendada, o fecho promete o arquivo, sem preços.
      expect(cotacao.fatos_do_evento('valores_guardados', run.reload)).to include(cotacao::ARQUIVO_A_CAMINHO)
      # Quem lê "não chegou" manda à mão, e o cliente recebe dois PDFs: a nota diz que a plataforma tenta sozinha.
      nota_do_fecho = conversation.messages.where(private: true).sole
      expect(nota_do_fecho.content).to include('vai tentar mandar o PDF sozinha', 'não precisa fazer nada agora')
    end
  end

  describe '#perform' do
    # Materializada ANTES de cada exemplo mexer no portal: o fecho roda com o portal fora e o PDF não sai nele.
    let!(:run) do
      cotacao_com_preco_guardado_e_prazo_vencido.tap do |linha|
        Autonomia::Agents::Tools::AsyncRunJob.new.perform(linha.id, 5)
      end
    end

    it 'publica o comparativo como anexo, sem legenda, quando o portal gera' do
      expect(bot_messages).to be_empty
      portal_gera

      described_class.new.perform(run.id, 0)

      anexo = bot_messages.sole.attachments.sole
      expect(bot_messages.sole.content).to be_nil
      expect(anexo.file.filename.to_s).to eq('Comparativo de seguro, placa ABC1D23.pdf')
      expect(anexo.file).to have_attributes(content_type: 'application/pdf', download: pdf)
      expect(described_class).not_to have_been_enqueued.with(run.id, 1)
      expect(Autonomia::Insurance::ResultadoDaCotacao.new(run.reload).comparativo_enviado?).to be(true)
      # O arquivo não chega mudo: depois dele, a Lia diz que o comparativo chegou.
      expect(eventos_disparados(run)).to eq(%w[valores_guardados comparativo_tardio])
      # A equipe, que leu no fecho que o PDF não chegou, fica sabendo que não precisa mandar.
      expect(notas_do_pdf_tardio.sole.content).to include('conseguiu mandar agora', 'Não precisa mandar')
    end

    # A FALA DE VERDADE: o turno de evento roda e a Lia fala, com os fatos do PDF tardio, depois do arquivo.
    it 'a Lia fala depois do PDF, com os fatos do arquivo que chegou depois' do
      portal_gera
      lia_responde('Te mandei em arquivo as opções, para você guardar.')

      described_class.new.perform(run.id, 0)
      Autonomia::Agents::Operate::EventoJob.new.perform(run.id, 'comparativo_tardio')

      expect(bot_messages.map(&:content)).to eq([nil, 'Te mandei em arquivo as opções, para você guardar.'])
      expect(bot_messages.last.content_attributes).to include(Autonomia::Agents::Tools::Evento::CHAVE => "#{run.id}:comparativo_tardio")
      expect(queries_da_lia.sole).to include('se na conversa você já tinha dito que mandaria')
    end

    # O JOB QUE CAI DEPOIS DO ACEITE (Redis fora no disparo): o retry não pede outro PDF, e ainda entrega a fala e a nota.
    it 'o retry depois do aceite dispara a fala e posta a nota, sem segundo PDF' do
      portal_gera
      chamadas = 0
      allow(Autonomia::Agents::Tools::Evento).to receive(:disparar).and_wrap_original do |original, *args, **kwargs|
        chamadas += 1
        raise Redis::CannotConnectError if chamadas == 1

        original.call(*args, **kwargs)
      end

      expect { described_class.new.perform(run.id, 0) }.to raise_error(Redis::CannotConnectError)
      described_class.new.perform(run.id, 0)

      expect(bot_messages.count).to eq(1)
      expect(eventos_disparados(run)).to eq(%w[valores_guardados comparativo_tardio])
      expect(notas_do_pdf_tardio.sole.content).to include('conseguiu mandar agora')
    end

    # PESSOA NO COMANDO (#313): a cotação não some. O PDF vira nota interna para ela, a Lia não fala, e a nota diz que
    # o arquivo é dela para mandar ao cliente.
    it 'com uma pessoa atendendo, o PDF fica para ela mandar, com a frase pronta' do
      portal_gera
      conversation.update!(assignee: create(:user, account: account, role: :agent))

      described_class.new.perform(run.id, 0)

      expect(bot_messages).to be_empty
      arquivo = conversation.messages.reload.where(private: true).select { |nota| nota.attachments.any? }
      expect(arquivo.size).to eq(1)
      expect(eventos_disparados(run)).not_to include('comparativo_tardio')
      expect(notas_do_pdf_tardio.sole.content).to include('o cliente ainda não recebeu', 'Segue em arquivo a comparação')
    end

    # O PDF ficou como nota interna e a pessoa saiu antes do retry: nem fala nem "chegou ao cliente".
    it 'no retry, o PDF que ficou como nota interna continua sem fala, mesmo com a pessoa fora' do
      portal_gera
      atendente = create(:user, account: account, role: :agent)
      conversation.update!(assignee: atendente)
      described_class.new.perform(run.id, 0)
      conversation.update!(assignee: nil)

      described_class.new.perform(run.id, 1)

      expect(eventos_disparados(run)).not_to include('comparativo_tardio')
      expect(notas_do_pdf_tardio.sole.content).to include('o cliente ainda não recebeu')
    end

    it 'nao manda um segundo PDF quando o primeiro ja foi aceito, mesmo com o portal devolvendo outra URL' do
      portal_gera

      lia_responde('Te mandei em arquivo as opções.')

      described_class.new.perform(run.id, 0)
      described_class.new.perform(run.id, 1)
      # O evento sai nas duas passadas; a fala, uma vez só (a marca na mensagem, conferida sob o lock).
      enqueued_jobs.select { |job| job[:job] == Autonomia::Agents::Operate::EventoJob && job[:args].second == 'comparativo_tardio' }
                   .each { |job| Autonomia::Agents::Operate::EventoJob.new.perform(*job[:args]) }

      expect(bot_messages.map(&:content)).to eq([nil, 'Te mandei em arquivo as opções.'])
      expect(notas_do_pdf_tardio.size).to eq(1)
    end

    it 'agenda a tentativa seguinte quando o portal ainda nao gerou' do
      described_class.new.perform(run.id, 0)

      expect(bot_messages).to be_empty
      expect(described_class).to have_been_enqueued.with(run.id, 1)
      expect(eventos_disparados(run)).not_to include('comparativo_tardio')
      expect(notas_do_pdf_tardio).to be_empty
    end

    it 'para na ultima tentativa, sem agendar outra' do
      described_class.new.perform(run.id, described_class::ESPERAS.size - 1)

      expect(bot_messages).to be_empty
      expect(described_class).not_to have_been_enqueued.with(run.id, described_class::ESPERAS.size)
      # Nenhuma tentativa deu certo: a Lia, que prometeu o arquivo, manda as opções em texto, e a equipe recebe o
      # caminho, gerar no portal e mandar.
      expect(eventos_disparados(run)).to eq(%w[valores_guardados comparativo_nao_saiu])
      expect(notas_do_pdf_tardio.sole.content).to include('não foi mandado ao cliente', 'gere o PDF no portal e mande já')
    end

    # A FALA DE VERDADE DO ÚLTIMO RECURSO (#3478): sem o arquivo de vez, a Lia manda as opções em texto.
    it 'na ultima tentativa sem arquivo a Lia fala com os fatos de quem vai mandar as opcoes em texto' do
      lia_responde('O arquivo não ficou pronto; seguem as opções aqui.')

      described_class.new.perform(run.id, described_class::ESPERAS.size - 1)
      Autonomia::Agents::Operate::EventoJob.new.perform(run.id, 'comparativo_nao_saiu')

      expect(bot_messages.map(&:content)).to eq(['O arquivo não ficou pronto; seguem as opções aqui.'])
      expect(queries_da_lia.sole).to include('o arquivo com a comparação não pôde ser gerado', 'consulte agora o especialista')
    end

    it 'nao pede ao portal pela execucao supersedida' do
      expect(portal).not_to receive(:quote_proposal)
      run.update_columns(status: 'superseded') # rubocop:disable Rails/SkipsModelValidations

      described_class.new.perform(run.id, 0)

      expect(bot_messages).to be_empty
    end

    it 'nao pede ao portal quando a conversa mudou de dono' do
      expect(portal).not_to receive(:quote_proposal)
      outra_caixa = create(:inbox, account: account)
      outro_vinculo = Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: outra_caixa, account: account,
                                                            agent_bot: create(:agent_bot, account: account))
      run.update_columns(agent_inbox_id: outro_vinculo.id) # rubocop:disable Rails/SkipsModelValidations

      described_class.new.perform(run.id, 0)

      expect(bot_messages).to be_empty
      expect(described_class).not_to have_been_enqueued.with(run.id, 1)
      expect(eventos_disparados(run)).not_to include('comparativo_nao_saiu')
      expect(notas_do_pdf_tardio.sole.content).to include('não foi mandado ao cliente', 'a IA não vai mandar')
    end

    # Na última tentativa também: sem o vínculo, a IA não fala, e a nota diz que é a pessoa quem manda.
    it 'na ultima tentativa com a conversa de outro dono, nao dispara a fala e a nota diz que a IA nao manda' do
      outra_caixa = create(:inbox, account: account)
      outro_vinculo = Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: outra_caixa, account: account,
                                                            agent_bot: create(:agent_bot, account: account))
      run.update_columns(agent_inbox_id: outro_vinculo.id) # rubocop:disable Rails/SkipsModelValidations

      described_class.new.perform(run.id, described_class::ESPERAS.size - 1)

      expect(eventos_disparados(run)).not_to include('comparativo_nao_saiu')
      expect(notas_do_pdf_tardio.sole.content).to include('a IA não vai mandar', 'gere o PDF no portal')
    end

    it 'nao manda o PDF dos dados antigos quando o cliente ja fez um pedido novo' do
      portal_gera
      Autonomia::Agents::ToolRun.open!(agent: agent, slug: cotacao.slug, arguments: { 'produto' => 'auto' },
                                       scope: { conversation_id: conversation.id, agent_inbox_id: agent_inbox.id })

      described_class.new.perform(run.id, 0)

      expect(bot_messages).to be_empty
    end

    it 'nao faz nada quando a execucao nao existe mais' do
      expect { described_class.new.perform(0, 0) }.not_to raise_error
    end
  end
end
