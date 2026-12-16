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
    allow_any_instance_of(Autonomia::Agents::Agent).to receive(:atende_cliente?).and_return(true) # rubocop:disable RSpec/AnyInstance
    stub_akad
    stub_documentos
  end

  def emissao(**troca)
    cotacao = cotacao_de_garantia(conversa, agente)
    emissoes.create!({ account: account, conversation: conversa, cotacao: cotacao, chave_da_garantia: 'g-1', estado: 'emitida', tentativa: 't',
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
    conversa.messages.where(private: privada).flat_map { |mensagem| mensagem.attachments.map { |anexo| anexo.file.filename.to_s } }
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
  end

  it 'um dia depois e ainda falta boleto: uma nota só', :aggregate_failures do
    emissao(tentada_em: 25.hours.ago)

    varrer
    travel_to agora + 30.minutes
    varrer

    expect(notas.sole).to include(AkadGarantia::CERTIFICADO)
  end

  it 'a Akad fora do ar: nada é dito, e a próxima rodada tenta de novo', :aggregate_failures do
    emissao
    stub_request(:get, "#{AkadGarantia::API}/reports/api/policies/getall").with(query: hash_including({})).to_return(status: 500)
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
