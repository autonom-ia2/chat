require 'rails_helper'

# #3967 — uma garantia é emitida no máximo uma vez na conta. O cliente da Akad é um dublê: nenhuma rede.
RSpec.describe Autonomia::Agents::Tools::Native::SeguroGarantia::Emissao do
  let(:account) { create(:account) }
  let(:agente) { Autonomia::Agents::Agent.create!(account: account, name: 'Agente', agent_type: 'custom') }
  let(:conversa) { create(:conversation, account: account) }
  let(:cliente) { instance_double(Autonomia::Seguradoras::Akad::Cliente) }
  let(:para_emitir) { { 'identificador' => 'abc', 'segurado' => { 'identity' => '11222333000181' } } }
  let(:cotacao) { criar }

  before do
    enable_test_encryption!
    allow(cliente).to receive_messages(propor: { 'preco' => 250.0, 'situacao' => 9, 'pendente' => false }, emitir: '0001')
  end

  def criar(**atributos)
    Autonomia::Agents::CotacaoDeGarantia.create!(
      { account: account, conversation: conversa, agent: agente, chave_do_pedido: SecureRandom.hex(4), chave_da_garantia: 'g-1',
        dados_pessoais: { 'para_emitir' => para_emitir }, expira_em: 1.day.from_now,
        cotacao: { 'preco' => 250.0, 'pendente' => false, 'parcelas' => [{ 'vezes' => 1 }, { 'vezes' => 2 }] } }.merge(atributos)
    )
  end

  def emitir(qual = cotacao, parcelas: 2)
    described_class.new(cotacao: qual, cliente: cliente).emitir(parcelas: parcelas, email: 'cliente@exemplo.test')
  end

  def erro(codigo, **opcoes)
    Autonomia::Seguradoras::Akad::Erro.new(codigo, **opcoes)
  end

  it 'proposta, emissão e o certificado guardado', :aggregate_failures do
    expect(emitir.estado).to eq(:emitida)

    expect(cliente).to have_received(:propor).with(para_emitir, email: 'cliente@exemplo.test').ordered
    expect(cliente).to have_received(:emitir).with(para_emitir, parcelas: 2).ordered
    expect(cotacao.reload).to have_attributes(emissao_estado: 'emitida', emissao: a_hash_including('certificado' => '0001', 'parcelas' => 2))
  end

  it 'a mesma garantia de novo, nesta cotação, vencida ou noutra conversa: não emite', :aggregate_failures do
    emitir
    cotacao.update!(expira_em: 1.day.ago)
    outra = criar(conversation: create(:conversation, account: account))

    expect(emitir.estado).to eq(:ja_emitida)
    expect(emitir(outra)).to have_attributes(estado: :ja_emitida, cotacao: cotacao)
    expect(cliente).to have_received(:emitir).once
  end

  it 'outra garantia, ou a mesma em outra conta, emite' do
    emitir
    conta = create(:account)
    agente_de_la = Autonomia::Agents::Agent.create!(account: conta, name: 'Outro', agent_type: 'custom')
    de_la = criar(account: conta, conversation: create(:conversation, account: conta), agent: agente_de_la)

    expect([emitir(criar(chave_da_garantia: 'g-2')).estado, emitir(de_la).estado]).to eq(%i[emitida emitida])
  end

  # A segunda chamada entra no meio da primeira, com a proposta no ar: é o caso em que só a conferência não basta.
  it 'duas chamadas no mesmo instante: a segunda espera, e sai uma emissão só', :aggregate_failures do
    outra = criar
    segunda = nil
    allow(cliente).to receive(:propor) do
      segunda ||= emitir(outra)
      { 'preco' => 250.0, 'pendente' => false }
    end

    expect(emitir.estado).to eq(:emitida)
    expect(segunda).to have_attributes(estado: :em_andamento, cotacao: cotacao)
    expect(cliente).to have_received(:emitir).once
  end

  # O índice único do banco, sem a leitura que vem antes dele.
  it 'se a leitura não vê a outra, o banco recusa a segunda', :aggregate_failures do
    criar(emissao_estado: 'emitindo', emissao_em: Time.current)
    emissao = described_class.new(cotacao: cotacao, cliente: cliente)
    respostas = [nil]
    allow(emissao).to receive(:com_emissao).and_wrap_original do |original|
      respostas.empty? ? original.call : respostas.shift
    end

    expect(emissao.emitir(parcelas: 1, email: 'cliente@exemplo.test').estado).to eq(:em_andamento)
    expect(cliente).not_to have_received(:propor)
  end

  it 'sem saber se emitiu: em conferência, e nunca mais emite sozinha', :aggregate_failures do
    allow(cliente).to receive(:emitir).and_raise(erro('indisponivel', pode_ter_feito: true))

    expect([emitir.estado, emitir.estado]).to eq(%i[em_conferencia em_conferencia])
    expect(cotacao.reload.emissao_estado).to eq('incerta')
    expect(cliente).to have_received(:emitir).once
  end

  it 'a Akad diz que já emitiu: em conferência, porque o certificado não veio' do
    allow(cliente).to receive(:emitir).and_raise(erro('ja_emitida'))

    expect(emitir.estado).to eq(:em_conferencia)
  end

  it 'recusa clara da Akad: nada fica marcado e dá para tentar de novo', :aggregate_failures do
    allow(cliente).to receive(:emitir).and_raise(erro('sem_permissao'))

    expect(emitir).to have_attributes(estado: :recusada, erro: have_attributes(codigo: 'sem_permissao'))
    expect(cotacao.reload).to have_attributes(emissao_estado: nil, emissao_em: nil, emissao: {})
  end

  it 'proposta com outro preço, pendente ou com erro: não emite e devolve a vez', :aggregate_failures do
    allow(cliente).to receive(:propor).and_return({ 'preco' => 300.0, 'pendente' => false }, { 'preco' => 250.0, 'pendente' => true })
    estados = Array.new(2) { emitir.estado }
    allow(cliente).to receive(:propor).and_raise(erro('indisponivel', pode_ter_feito: true))

    expect(estados + [emitir.estado]).to eq(%i[preco_mudou pendente recusada])
    expect(cotacao.reload.emissao_estado).to be_nil
    expect(cliente).not_to have_received(:emitir)
  end

  it 'vencida, pendente ou parcela que não existe: nem chama a Akad', :aggregate_failures do
    estados = [emitir(criar(expira_em: nil)), emitir(criar(cotacao: { 'pendente' => true })), emitir(parcelas: 7)].map(&:estado)

    expect(estados).to eq(%i[vencida pendente parcelas_invalidas])
    expect(cliente).not_to have_received(:propor)
  end

  it 'o processo morreu: antes da emissão, retoma; depois, vira conferência', :aggregate_failures do
    cotacao.update!(emissao_estado: 'preparando', emissao_em: 5.minutes.ago)
    outra = criar(chave_da_garantia: 'g-2', emissao_estado: 'emitindo', emissao_em: 5.minutes.ago)

    expect(emitir(outra).estado).to eq(:em_conferencia)
    expect(cliente).not_to have_received(:emitir)
    expect(emitir.estado).to eq(:emitida)
  end

  it 'perdeu a vez enquanto a proposta ia: não emite' do
    allow(cliente).to receive(:propor) do
      cotacao.update!(emissao: { 'tentativa' => 'de-outra-chamada' })
      { 'preco' => 250.0, 'pendente' => false }
    end

    expect(emitir.estado).to eq(:em_andamento)
    expect(cliente).not_to have_received(:emitir)
  end

  it 'emitiu e o banco falhou: em conferência, com o certificado no log', :aggregate_failures do
    allow(Rails.logger).to receive(:error)
    allow(cliente).to receive(:emitir) do
      cotacao.update!(emissao: { 'tentativa' => 'de-outra-chamada' })
      '0001'
    end

    expect(emitir.estado).to eq(:em_conferencia)
    expect(Rails.logger).to have_received(:error).with(a_string_including('emitida_sem_registro', 'certificado=0001'))
  end
end
