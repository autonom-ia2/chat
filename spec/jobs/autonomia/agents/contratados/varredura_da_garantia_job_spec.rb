require 'rails_helper'

# #3967 — depois de emitir: a varredura, a apólice e os boletos na conversa, e a emissão que a Akad não confirmou. A Akad é de
# mentira (`AkadGarantia`).
RSpec.describe Autonomia::Agents::Contratados::VarreduraDaGarantiaJob, type: :job do
  include AkadGarantia

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:conversa) { create(:conversation, account: account, assignee: nil) }
  let(:agente) { Autonomia::Agents::Agent.create!(account: account, name: 'Garantia', agent_type: 'custom') }
  let(:agora) { Time.utc(2026, 12, 16, 15, 0, 0) }
  let(:emissoes) { Autonomia::Agents::EmissaoDeGarantia }

  around { |exemplo| no_ambiente_da_akad { exemplo.run } }

  before do
    enable_test_encryption!
    travel_to agora
    acesso_akad(agente)
    allow(Autonomia::Agents::Config).to receive(:enabled?).and_return(true)
    por_na_caixa(conversa)
    allow_any_instance_of(Autonomia::Agents::Agent).to receive(:atende_cliente?).and_return(true) # rubocop:disable RSpec/AnyInstance
    stub_akad
    stub_documentos
  end

  def por_na_caixa(na_conversa)
    Autonomia::Agents::AgentInbox.create!(agent: agente, inbox: na_conversa.inbox, account: account, agent_bot: create(:agent_bot, account: account))
  end

  def emissao(na_conversa: conversa, **troca)
    cotacao = cotacao_de_garantia(na_conversa, agente)
    emissoes.create!({ account: account, conversation: na_conversa, cotacao: cotacao, chave_da_garantia: 'g-1', estado: 'emitida', tentativa: 't',
                       tentada_em: 10.minutes.ago, parcelas: 2, certificado: AkadGarantia::CERTIFICADO,
                       proposta: cotacao.cotacao.slice('numero', 'identificador', 'operacao') }.merge(troca))
  end

  def stub_documentos(apolice: akad_fixture('apolice'), boletos: akad_fixture('boletos'))
    caminho = "#{AkadGarantia::API}/reports/api/policies"
    stub_request(:get, "#{caminho}/getall").with(query: hash_including({})).to_return(status: 200, body: apolice.to_json)
    stub_request(:get, "#{caminho}/installments/NoAut").with(query: hash_including({})).to_return(status: 200, body: boletos.to_json)
    [*apolice.pluck('url'), *boletos.pluck('urlBillet')].compact.each { |url| stub_request(:get, url).to_return(status: 200, body: '%PDF-1.7 x') }
  end

  def stub_lista(*cotacoes)
    stub_request(:get, "#{AkadGarantia::API}/quotation/api/quotation/all-limited")
      .with(query: hash_including('operationCode' => 'PROTECTOR_LICITANTE')).to_return(status: 200, body: { data: cotacoes }.to_json)
  end

  def varrer
    perform_enqueued_jobs(only: Autonomia::Agents::Contratados::AcompanharGarantiaJob) { described_class.new.perform }
  end

  def arquivos(privada: false)
    conversa.messages.where(private: privada).order(:id).flat_map { |mensagem| mensagem.attachments.map { |anexo| anexo.file.filename.to_s } }
  end

  def notas
    conversa.messages.where(private: true).where.not(content: nil).pluck(:content)
  end

  it 'manda cada documento uma vez, conforme a Akad gera, e conclui', :aggregate_failures do
    alvo = emissao
    varrer
    expect(arquivos).to eq(%w[apolice-seguro-garantia.pdf boleto-1-de-2-vence-01-02-2030.pdf])
    expect(alvo.reload.concluida_em).to be_nil

    travel_to agora + 5.minutes
    segundo, primeiro = akad_fixture('boletos')
    stub_documentos(boletos: [segundo.merge('urlBillet' => 'https://exemploakad.blob.core.windows.net/public/files/2.pdf'), primeiro])
    varrer
    expect(arquivos.last(2)).to eq(%w[boleto-1-de-2-vence-01-02-2030.pdf boleto-2-de-2-vence-01-03-2030.pdf])
    expect(arquivos.size).to eq(3)
    expect(alvo.reload.concluida_em).to be_present
    expect(conversa.messages.pluck(:content)).to all(be_blank)
  end

  it 'outra passada que já mandou o documento: não manda de novo, e o PDF baixado vai para a limpeza', :aggregate_failures do
    alvo = emissao
    velha = emissoes.find(alvo.id)
    varrer

    Autonomia::Agents::Tools::Native::SeguroGarantia::Acompanhamento.new(velha).conferir

    expect(arquivos.size).to eq(2)
  end

  it 'com responsável na conversa: nota privada e o aviso à equipe', :aggregate_failures do
    conversa.update!(assignee: create(:user, account: account))
    emissao

    varrer

    expect(arquivos).to be_empty
    expect(arquivos(privada: true).size).to eq(2)
    expect(notas.sole).to include('mande você')
    no_turno = Autonomia::Agents::Tools::Native::SeguroGarantia::CotacaoNoTurno
    expect(no_turno.texto(conversation: conversa, agent: agente)).to include('"equipe_vai_mandar":true')
  end

  it 'o agente saiu da caixa enquanto isso: nota privada, e nada ao cliente', :aggregate_failures do
    emissao
    Autonomia::Agents::AgentInbox.find_by(agent: agente).destroy!

    varrer

    expect(arquivos).to be_empty
    expect(arquivos(privada: true).size).to eq(2)
  end

  it 'conversa resolvida: o cliente recebe os documentos, e ela continua resolvida', :aggregate_failures do
    conversa.update!(status: :resolved)
    segundo, primeiro = akad_fixture('boletos')
    stub_documentos(boletos: [segundo.merge('urlBillet' => 'https://exemploakad.blob.core.windows.net/public/files/2.pdf'), primeiro])
    alvo = emissao

    varrer

    expect(arquivos.size).to eq(3)
    expect(alvo.reload.concluida_em).to be_present
    expect(conversa.reload).to be_resolved
  end

  describe 'no WhatsApp, entregue é o que o canal aceitou' do
    let(:canal) { create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false) }
    let(:conversa) { create(:conversation, account: account, inbox: canal.inbox, assignee: nil) }
    let(:do_agente) { conversa.messages.outgoing.where(private: false) }

    before do
      create(:message, account: account, inbox: canal.inbox, conversation: conversa, message_type: :incoming, sender: conversa.contact)
      segundo, primeiro = akad_fixture('boletos')
      stub_documentos(boletos: [segundo.merge('urlBillet' => 'https://exemploakad.blob.core.windows.net/public/files/2.pdf'), primeiro])
    end

    it 'na fila não conclui; com os três aceitos, conclui sem mandar de novo', :aggregate_failures do
      alvo = emissao
      varrer
      expect(do_agente.count).to eq(3)
      expect(alvo.reload.concluida_em).to be_nil

      do_agente.each { |mensagem| mensagem.update!(source_id: "wamid.#{mensagem.id}") }
      travel_to agora + 5.minutes
      varrer
      expect(do_agente.count).to eq(3)
      expect(alvo.reload.concluida_em).to be_present
    end

    it 'a janela de 24 horas fechou: nota privada, e a conversa resolvida volta para a fila da equipe', :aggregate_failures do
      conversa.messages.incoming.update_all(created_at: 25.hours.ago) # rubocop:disable Rails/SkipsModelValidations
      conversa.update!(status: :resolved)
      alvo = emissao

      varrer

      expect(do_agente.where.not(message_type: :activity).count).to eq(0)
      expect(arquivos(privada: true).size).to eq(3)
      expect(notas.sole).to include('mande você')
      expect(conversa.reload).to be_open
      expect(alvo.reload.concluida_em).to be_present
    end

    it 'o boleto que chega depois de a equipe mandar os primeiros também abre a conversa', :aggregate_failures do
      conversa.messages.incoming.update_all(created_at: 25.hours.ago) # rubocop:disable Rails/SkipsModelValidations
      stub_documentos
      alvo = emissao
      varrer
      expect(arquivos(privada: true).size).to eq(2)
      conversa.reload.update!(status: :resolved)

      segundo, primeiro = akad_fixture('boletos')
      stub_documentos(boletos: [segundo.merge('urlBillet' => 'https://exemploakad.blob.core.windows.net/public/files/2.pdf'), primeiro])
      travel_to agora + 5.minutes
      varrer

      expect(arquivos(privada: true).size).to eq(3)
      expect(conversa.reload).to be_open
      expect(notas.size).to eq(2)
      expect(alvo.reload.concluida_em).to be_present
    end

    it 'o que falhou no canal vai para a equipe, uma vez, e só então conclui', :aggregate_failures do
      alvo = emissao
      varrer
      falhou, *outras = do_agente.order(:id).to_a
      falhou.update!(status: :failed)
      outras.each { |mensagem| mensagem.update!(source_id: "wamid.#{mensagem.id}") }

      [5, 10].each do |minutos|
        travel_to agora + minutos.minutes
        varrer
      end

      expect(do_agente.count).to eq(3)
      expect(arquivos(privada: true)).to eq(%w[apolice-seguro-garantia.pdf])
      expect(notas.sole).to include('mande você')
      expect(alvo.reload.concluida_em).to be_present
    end
  end

  it 'a consulta da apólice falha: os boletos saem assim mesmo' do
    emissao
    stub_request(:get, "#{AkadGarantia::API}/reports/api/policies/getall").with(query: hash_including({})).to_return(status: 500)

    varrer

    expect(arquivos).to eq(%w[boleto-1-de-2-vence-01-02-2030.pdf])
  end

  it 'a lista mistura garantias: nenhum boleto sai, para não ir o de outro cliente' do
    emissao
    stub_documentos(boletos: akad_fixture('boletos') + akad_fixture('boletos'))

    varrer

    expect(arquivos).to eq(%w[apolice-seguro-garantia.pdf])
  end

  it 'boletos de dois parcelamentos na mesma lista, ou de um que não é o desta emissão: nenhum boleto sai', :aggregate_failures do
    emissao
    segundo, primeiro = akad_fixture('boletos')
    de_tres = segundo.merge('number' => '2/3', 'urlBillet' => 'https://exemploakad.blob.core.windows.net/public/files/2.pdf')

    [[de_tres, primeiro], [de_tres]].each_with_index do |lista, rodada|
      travel_to agora + (rodada * 5).minutes
      stub_documentos(boletos: lista)
      varrer
      expect(arquivos).to eq(%w[apolice-seguro-garantia.pdf])
    end
  end

  it 'documentos com a equipe, e a nota falhou: só conclui depois de avisar', :aggregate_failures do
    conversa.update!(assignee: create(:user, account: account))
    segundo, primeiro = akad_fixture('boletos')
    stub_documentos(boletos: [segundo.merge('urlBillet' => 'https://exemploakad.blob.core.windows.net/public/files/2.pdf'), primeiro])
    alvo = emissao
    allow(Autonomia::Insurance::NotaNaHora).to receive(:postar).and_return(nil)
    varrer
    expect(alvo.reload.concluida_em).to be_nil

    allow(Autonomia::Insurance::NotaNaHora).to receive(:postar).and_call_original
    travel_to agora + 5.minutes
    varrer
    expect(alvo.reload.concluida_em).to be_present
    expect(notas.size).to eq(1)
  end

  it 'um dia depois, e a nota falhou: a próxima rodada tenta de novo', :aggregate_failures do
    alvo = emissao(tentada_em: 25.hours.ago)
    allow(Autonomia::Insurance::NotaNaHora).to receive(:postar).and_return(nil)
    varrer
    expect(alvo.reload.avisada_em).to be_nil

    allow(Autonomia::Insurance::NotaNaHora).to receive(:postar).and_call_original
    travel_to agora + 30.minutes
    varrer
    expect(alvo.reload.avisada_em).to be_present
    expect(notas.size).to eq(1)
  end

  it 'o armazenamento recusa o PDF: o erro sobe, e um dia depois a equipe é avisada assim mesmo', :aggregate_failures do
    alvo = emissao(tentada_em: 25.hours.ago)
    allow(Autonomia::Agents::Tools::Native::SeguroGarantia::EntregaDaMinuta).to receive(:gravar).and_raise(IOError)

    expect { Autonomia::Agents::Tools::Native::SeguroGarantia::Acompanhamento.new(alvo).conferir }.to raise_error(IOError)
    expect(notas.sole).to include(AkadGarantia::CERTIFICADO)
  end

  it 'um dia depois e ainda falta boleto: uma nota só', :aggregate_failures do
    emissao(tentada_em: 25.hours.ago)

    varrer
    travel_to agora + 30.minutes
    varrer

    expect(notas.sole).to include(AkadGarantia::CERTIFICADO)
  end

  it 'um dia depois, na conversa resolvida: ela abre para a equipe uma vez, e a que a equipe resolver fica resolvida', :aggregate_failures do
    conversa.update!(status: :resolved)
    emissao(tentada_em: 25.hours.ago)
    varrer
    expect(conversa.reload).to be_open
    expect(notas.sole).to include('mande ao cliente')

    conversa.update!(status: :resolved)
    travel_to agora + 30.minutes
    varrer
    expect(conversa.reload).to be_resolved
    expect(notas.size).to eq(1)
  end

  describe 'a passagem que não chega a uma pessoa' do
    let!(:admin) { create(:user, account: account, role: :administrator) }
    let(:avisos) { Notification.where(user: admin, notification_type: :conversation_handoff_request, primary_actor: conversa) }

    it 'o banco falha na passagem: o administrador é avisado e a nota sai', :aggregate_failures do
      alvo = emissao(tentada_em: 25.hours.ago)
      allow_any_instance_of(Conversation).to receive(:bot_handoff!).and_raise(ActiveRecord::Deadlocked) # rubocop:disable RSpec/AnyInstance

      varrer

      expect(avisos.count).to eq(1)
      expect(notas.size).to eq(1)
      expect(alvo.reload.avisada_em).to be_present
    end

    it 'a regra entrega a outro agente de IA, sem ninguém à espera: o administrador é avisado' do
      emissao(tentada_em: 25.hours.ago)
      allow_any_instance_of(Conversation).to receive(:bot_handoff!).and_return(nil) # rubocop:disable RSpec/AnyInstance

      varrer

      expect(avisos.count).to eq(1)
    end

    it 'nem a passagem nem o aviso: sem nota, e a próxima rodada tenta de novo', :aggregate_failures do
      alvo = emissao(tentada_em: 25.hours.ago)
      allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar_administradores).and_raise(ActiveRecord::Deadlocked)
      allow_any_instance_of(Conversation).to receive(:bot_handoff!).and_raise(ActiveRecord::Deadlocked) # rubocop:disable RSpec/AnyInstance

      varrer

      expect(notas).to be_empty
      expect(alvo.reload.avisada_em).to be_nil
    end
  end

  it 'um dia depois, com uma pessoa na conversa aberta: a nota sai e a conversa continua com ela', :aggregate_failures do
    pessoa = create(:user, account: account)
    conversa.update!(assignee: pessoa)
    emissao(tentada_em: 25.hours.ago)

    varrer

    expect(conversa.reload.assignee).to eq(pessoa)
    expect(notas).to include(a_string_including(AkadGarantia::CERTIFICADO))
  end

  it 'a Akad fora do ar: nada é dito, e a próxima rodada tenta de novo', :aggregate_failures do
    emissao
    %w[getall installments/NoAut].each do |rota|
      stub_request(:get, "#{AkadGarantia::API}/reports/api/policies/#{rota}").with(query: hash_including({})).to_return(status: 500)
    end
    varrer
    expect(conversa.messages).to be_empty

    travel_to agora + 5.minutes
    stub_documentos
    varrer
    expect(arquivos.size).to eq(2)
  end

  describe 'a emissão sem confirmação' do
    let(:cotada) { { identifier: 'abc', status: 7, certificateNumber: nil } }

    it 'achou a apólice pela cotação: passa a emitida e os documentos vão', :aggregate_failures do
      alvo = emissao(estado: 'incerta', certificado: nil, erro: 'indisponivel')
      stub_lista({ identifier: 'outra', status: 5, certificateNumber: '999' },
                 { identifier: 'abc', status: 5, certificateNumber: AkadGarantia::CERTIFICADO })

      varrer

      expect(alvo.reload).to have_attributes(estado: 'emitida', certificado: AkadGarantia::CERTIFICADO, erro: nil)
      expect(arquivos.size).to eq(2)
    end

    it 'cotada dias antes: acha também pela data da cotação' do
      alvo = emissao(estado: 'incerta', certificado: nil)
      alvo.cotacao.update!(created_at: 6.days.ago)
      stub_lista(cotada.merge(identifier: 'outra'))
      stub_request(:get, "#{AkadGarantia::API}/quotation/api/quotation/all-limited")
        .with(query: hash_including('startDate' => '2026-12-09', 'endDate' => '2026-12-17'))
        .to_return(status: 200, body: { data: [cotada.merge(status: 5, certificateNumber: AkadGarantia::CERTIFICADO)] }.to_json)

      varrer

      expect(alvo.reload.estado).to eq('emitida')
    end

    it 'a que parou no meio da emissão também é conferida' do
      alvo = emissao(estado: 'emitindo', certificado: nil)
      stub_lista({ identifier: 'abc', status: 5, certificateNumber: AkadGarantia::CERTIFICADO })

      varrer

      expect(alvo.reload.estado).to eq('emitida')
    end

    it 'não achou: a trava fica, e um dia depois a equipe é avisada', :aggregate_failures do
      alvo = emissao(estado: 'incerta', certificado: nil)
      stub_lista(cotada)
      varrer
      expect(alvo.reload.estado).to eq('incerta')
      expect(notas).to be_empty

      travel_to agora + 25.hours
      varrer
      expect(alvo.reload.estado).to eq('incerta')
      expect(notas.sole).to include(AkadGarantia::MINUTA)
    end
  end

  it 'reserva só quem está na janela e fora do espaço entre conferências', :aggregate_failures do
    alvo = emissao
    reservadas = -> { described_class.new.send(:reservadas) }
    { { tentada_em: 1.minute.ago } => 0, { tentada_em: 6.days.ago } => 0, { tentada_em: 10.minutes.ago, concluida_em: agora } => 0,
      { concluida_em: nil, estado: 'preparando' } => 0, { estado: 'emitida', conferida_em: 3.minutes.ago } => 0,
      { conferida_em: 5.minutes.ago } => 1, { tentada_em: 2.hours.ago, conferida_em: 5.minutes.ago } => 0,
      { conferida_em: 30.minutes.ago } => 1 }.each do |troca, quantas|
      alvo.update!(troca)
      expect(reservadas.call.size).to eq(quantas), troca.inspect
    end
  end

  it 'a fila fora do ar não derruba quem acabou de emitir' do
    alvo = emissao
    job = Autonomia::Agents::Contratados::AcompanharGarantiaJob
    allow(job).to receive(:set).and_raise(RedisClient::CannotConnectError)

    expect { job.depois_de_emitir(alvo.cotacao) }.not_to raise_error
  end
end
