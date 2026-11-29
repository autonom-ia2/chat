require 'rails_helper'

# #3273 (T13 correção 1) — o plano que a cotação grava primeiro (`Cotacao.chave_inicial`): sem personalizado, sem plano
# mantido e sem Completo, vale o último pronto, nunca uma simulação `ajuste_N` (a `simular_seguro_auto` acrescenta as
# simulações no fim dos planos).
RSpec.describe Autonomia::Agents::Tools::Native::SeguroAuto::Cotacao do
  def cotacao_com(*chaves)
    Autonomia::Agents::CotacaoDeAuto.new(planos: chaves.map { |chave| { 'chave' => chave, 'nome' => chave, 'selecao' => {} } })
  end

  it 'sem Completo: o último pronto, pulando as simulações do fim' do
    expect(described_class.chave_inicial(cotacao_com('roubo_e_furto', 'terceiros', 'ajuste_1', 'ajuste_2'), nil)).to eq('terceiros')
  end

  it 'com Completo: o Completo, mesmo com simulações depois dele' do
    expect(described_class.chave_inicial(cotacao_com('roubo_e_furto', 'completo', 'ajuste_1'), nil)).to eq('completo')
  end

  it 'o plano mantido, quando a cotação o tem, vem antes do Completo' do
    expect(described_class.chave_inicial(cotacao_com('terceiros', 'completo', 'ajuste_1'), 'ajuste_1')).to eq('ajuste_1')
  end

  it 'o plano pronto pedido pelo nome vem antes do Completo; chave que a cotação não tem volta ao Completo' do
    cotacao = cotacao_com('roubo_e_furto', 'terceiros', 'completo')

    expect(described_class.chave_inicial(cotacao, nil, 'roubo_e_furto')).to eq('roubo_e_furto')
    expect(described_class.chave_inicial(cotacao, nil, 'ouro')).to eq('completo')
    expect(described_class.chave_inicial(cotacao_com('roubo_e_furto', 'completo'), nil, 'terceiros')).to eq('completo')
  end
end
