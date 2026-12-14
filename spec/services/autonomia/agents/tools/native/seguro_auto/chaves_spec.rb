require 'rails_helper'

# #3273 — as chaves de idempotência da cotação e da proposta do Seguro Auto: JSON canônico e HMAC por domínio.
RSpec.describe Autonomia::Agents::Tools::Native::SeguroAuto::Chaves do
  let(:corpo) do
    { 'plate' => 'ABC1D23', 'vehicle_fipe_code' => '023108-8', 'under_24' => false,
      'insured' => { 'cpf_cnpj' => '12345678909', 'birth_date' => '1985-03-15', 'cep' => '30110000' } }
  end
  let(:proposta) do
    { cotacao_id: 7, plano: 'completo', selecao: { 'roubo-e-furto' => 'theft-total-loss', 'danos-materiais' => 'material-100k' },
      parcelas: 10, email: 'joana@exemplo.test', telefone: '31999990000', inicio: nil, ci: nil }
  end

  def do_pedido(corpo, conversation_id: 42)
    described_class.do_pedido(conversation_id: conversation_id, corpo_canonico: corpo)
  end

  it 'mesmo dado em outra ordem de chaves = mesma chave' do
    invertido = corpo.to_a.reverse.to_h.merge('insured' => corpo['insured'].to_a.reverse.to_h)
    selecao_invertida = proposta[:selecao].to_a.reverse.to_h

    expect(do_pedido(invertido)).to eq(do_pedido(corpo))
    expect(described_class.da_proposta(**proposta, selecao: selecao_invertida)).to eq(described_class.da_proposta(**proposta))
  end

  it 'e-mail diferente = outra chave' do
    expect(described_class.da_proposta(**proposta, email: 'outro@exemplo.test')).not_to eq(described_class.da_proposta(**proposta))
  end

  it 'e-mail com maiúscula ou espaço, ou telefone com máscara = mesma chave' do
    base = described_class.da_proposta(**proposta)

    expect(described_class.da_proposta(**proposta, email: ' Joana@Exemplo.TEST ')).to eq(base)
    expect(described_class.da_proposta(**proposta, telefone: '(31) 99999-0000')).to eq(base)
  end

  it 'telefone com DDI 55, parcelas em texto, código CI com espaço ou minúscula = mesma chave' do
    com_ci = proposta.merge(ci: 'CI-1')
    base = described_class.da_proposta(**com_ci)

    expect(described_class.da_proposta(**com_ci, telefone: '+55 (31) 99999-0000')).to eq(base)
    expect(described_class.da_proposta(**com_ci, telefone: '5531999990000')).to eq(base)
    # Zero de operadora e prefixo internacional: nenhum DDD começa com 0.
    expect(described_class.da_proposta(**com_ci, telefone: '031 99999-0000')).to eq(base)
    expect(described_class.da_proposta(**com_ci, telefone: '0055 31 99999-0000')).to eq(base)
    expect(described_class.da_proposta(**com_ci, parcelas: '10')).to eq(base)
    expect(described_class.da_proposta(**com_ci, ci: ' CI-1 ')).to eq(base)
    expect(described_class.da_proposta(**com_ci, ci: 'ci-1')).to eq(base)
  end

  it 'telefone de DDD 55 sem DDI não perde o DDD' do
    expect(described_class.da_proposta(**proposta, telefone: '55999990000'))
      .not_to eq(described_class.da_proposta(**proposta, telefone: '999990000'))
  end

  it 'início ou código CI ausente e vazio = mesma chave' do
    expect(described_class.da_proposta(**proposta, inicio: nil, ci: nil))
      .to eq(described_class.da_proposta(**proposta, inicio: '', ci: ' '))
  end

  it 'e-mail ou telefone ausente e vazio = mesma chave' do
    expect(described_class.da_proposta(**proposta, email: nil, telefone: nil))
      .to eq(described_class.da_proposta(**proposta, email: '', telefone: ''))
  end

  it 'parcelas, plano, telefone, início ou código CI diferentes = outra chave' do
    base = described_class.da_proposta(**proposta)
    trocas = [{ parcelas: 1 }, { plano: 'roubo_e_furto' }, { telefone: '31988880000' }, { inicio: '2026-12-10' }, { ci: 'CI-1' }]

    expect(trocas.map { |troca| described_class.da_proposta(**proposta, **troca) }).to all(satisfy { |chave| chave != base })
  end

  it 'início como data ou como texto AAAA-MM-DD = mesma chave' do
    expect(described_class.da_proposta(**proposta, inicio: Date.new(2026, 12, 10)))
      .to eq(described_class.da_proposta(**proposta, inicio: '2026-12-10'))
  end

  it 'o mesmo pedido em outra conversa = outra chave' do
    expect(do_pedido(corpo, conversation_id: 43)).not_to eq(do_pedido(corpo))
  end

  it 'chave não contém o CPF' do
    chave = do_pedido(corpo)

    expect(chave.size).to eq(64)
    expect(chave.delete('0-9a-f')).to be_empty
    expect(chave).not_to include('12345678909', 'ABC1D23')
  end

  it 'pedido e proposta ficam em domínios separados' do
    dado = { 'x' => 1 }

    expect(described_class.hmac(described_class::DOMINIO_DO_PEDIDO, dado))
      .not_to eq(described_class.hmac(described_class::DOMINIO_DA_PROPOSTA, dado))
  end
end
