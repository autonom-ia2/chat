require 'rails_helper'

RSpec.describe Autonomia::Agents::CotacaoDeAuto do
  let(:account) { create(:account) }
  let(:agente) { Autonomia::Agents::Agent.create!(account: account, name: 'Agente', agent_type: 'custom') }
  let(:conversa) { create(:conversation, account: account) }
  let(:cpf) { '12345678909' }

  before { enable_test_encryption! }

  def criar_cotacao(agent: agente, **atributos)
    described_class.create!({ account: account, conversation: conversa, agent: agent, quote_id: SecureRandom.hex(4),
                              chave_do_pedido: SecureRandom.hex(8) }.merge(atributos))
  end

  it 'dados pessoais saem cifrados no banco e voltam como hash de chave string' do
    cotacao = criar_cotacao(dados_pessoais: { 'cpf' => cpf, 'placa' => 'ABC1D23', 'nome' => 'JOANA EXEMPLO' })

    cru = ActiveRecord::Base.connection.select_value("SELECT dados_pessoais FROM autonomia_cotacoes_de_auto WHERE id = #{cotacao.id}")
    expect(JSON.parse(cru).keys).to include('p', 'h')
    expect(cru).not_to include(cpf)
    expect(cru).not_to include('ABC1D23')
    expect(cru).not_to include('JOANA')
    expect(described_class.find(cotacao.id).dados_pessoais).to eq('cpf' => cpf, 'placa' => 'ABC1D23', 'nome' => 'JOANA EXEMPLO')
  end

  it 'sem dados pessoais a coluna fica nula e lê hash vazio' do
    cotacao = criar_cotacao

    cru = ActiveRecord::Base.connection.select_value("SELECT dados_pessoais FROM autonomia_cotacoes_de_auto WHERE id = #{cotacao.id}")
    expect(cru).to be_nil
    expect(described_class.find(cotacao.id).dados_pessoais).to eq({})
  end

  it 'recusa gravar dados pessoais sem cofre configurado' do
    allow(Chatwoot).to receive(:encryption_configured?).and_return(false)

    expect { criar_cotacao(dados_pessoais: { 'cpf' => cpf }) }.to raise_error(ActiveRecord::RecordInvalid)
  end

  def nova_cotacao(**atributos)
    described_class.new({ account: account, conversation: conversa, agent: agente, quote_id: 'q', chave_do_pedido: 'c' }.merge(atributos))
  end

  it 'recusa conversa de outra conta' do
    expect(nova_cotacao(conversation: create(:conversation)).tap(&:valid?).errors.of_kind?(:conversation, :invalid)).to be(true)
  end

  it 'recusa agente de outra conta' do
    alheio = Autonomia::Agents::Agent.create!(account: create(:account), name: 'Alheio', agent_type: 'custom')

    expect(nova_cotacao(agent: alheio).tap(&:valid?).errors.of_kind?(:agent, :invalid)).to be(true)
  end

  it 'aceita conversa e agente da conta da linha' do
    expect(nova_cotacao).to be_valid
  end

  it 'nasce com os jsonb vazios' do
    cotacao = criar_cotacao.reload

    expect([cotacao.veiculo, cotacao.condicoes, cotacao.opcoes, cotacao.gravado, cotacao.pdf]).to all(eq({}))
    expect(cotacao.planos).to eq([])
    expect(cotacao.proposta).to be_nil
  end

  it 'ultima_da_conversa só deste agente' do
    criar_cotacao(quote_id: 'q-velha')
    deste = criar_cotacao(quote_id: 'q-deste')
    outro = Autonomia::Agents::Agent.create!(account: account, name: 'Outro', agent_type: 'custom')
    criar_cotacao(agent: outro, quote_id: 'q-outro')

    expect(described_class.ultima_da_conversa(conversa.id, agente.id)).to eq(deste)
    expect(described_class.ultima_da_conversa(conversa.id, outro.id).quote_id).to eq('q-outro')
  end

  it 'vencida? pelo expira_em' do
    agora = Time.zone.parse('2026-12-01 10:00')
    expect(criar_cotacao(expira_em: agora + 1.minute).vencida?(agora)).to be(false)
    expect(criar_cotacao(expira_em: agora).vencida?(agora)).to be(true)
    expect(criar_cotacao(expira_em: agora - 1.day).vencida?(agora)).to be(true)
    expect(criar_cotacao(expira_em: nil).vencida?(agora)).to be(true)
  end

  it 'plano pela chave; chave desconhecida é nil' do
    cotacao = criar_cotacao(planos: [{ 'chave' => 'completo', 'nome' => 'Completo' }, { 'chave' => 'terceiros' }])

    expect(cotacao.plano('completo')['nome']).to eq('Completo')
    expect(cotacao.plano('personalizado')).to be_nil
  end

  it 'renovacao? pelas condições' do
    expect(criar_cotacao(condicoes: { 'renovacao' => true }).renovacao?).to be(true)
    expect(criar_cotacao(condicoes: { 'renovacao' => false }).renovacao?).to be(false)
    expect(criar_cotacao.renovacao?).to be(false)
  end
end
