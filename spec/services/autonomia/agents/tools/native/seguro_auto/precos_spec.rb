require 'rails_helper'

# #3273 — o preço anual sai sempre do `POST /pricing` (`annual`), arredondado a centavos e sem a comissão. Resposta
# real anonimizada: `spec/fixtures/files/justos/pricing_completo.json` (plano Completo).
RSpec.describe Autonomia::Agents::Tools::Native::SeguroAuto::Precos do
  let(:annual_cru) { JSON.parse(file_fixture('justos/pricing_completo.json').read)['annual'] }
  let(:annual) { Autonomia::Seguradoras::Justos::Recortes.preco_anual({ 'annual' => annual_cru }) }

  def codigo_do_erro
    yield
    nil
  rescue Autonomia::Seguradoras::Justos::Cliente::Erro => e
    e.codigo
  end

  it 'total 3454,08; à vista 3118,92; faixas 1, 2–4 (3286,92) e 5–10 (3454,08, parcela 345,41)' do
    expect(described_class.de(annual)).to eq(
      'total' => '3454.08', 'a_vista' => '3118.92', 'max_parcelas' => 10,
      'faixas' => [
        { 'de' => 1, 'ate' => 1, 'total' => '3118.92', 'parcela' => '3118.92' },
        { 'de' => 2, 'ate' => 4, 'total' => '3286.92', 'parcela' => '821.73' },
        { 'de' => 5, 'ate' => 10, 'total' => '3454.08', 'parcela' => '345.41' }
      ]
    )
  end

  it 'parcela de 345,408 vira 345,41' do
    annual = { 'total' => 3454.08, 'installments' => [{ 'months' => 1, 'amount' => 3454.08, 'total_amount' => 3454.08 },
                                                      { 'months' => 10, 'amount' => 345.408, 'total_amount' => 3454.08 }] }

    expect(described_class.de(annual)['faixas'].last).to eq('de' => 10, 'ate' => 10, 'total' => '3454.08', 'parcela' => '345.41')
  end

  it 'não expõe commission_amount, mesmo recebendo o anual cru' do
    precos = described_class.de(annual_cru)

    expect(annual_cru['installments'].first).to have_key('commission_amount')
    expect(precos.keys).to eq(%w[total a_vista faixas max_parcelas])
    expect(precos['faixas'].map(&:keys)).to all(eq(%w[de ate total parcela]))
    expect(precos).to eq(described_class.de(annual))
  end

  it 'meses fora de ordem e pulados não juntam faixa' do
    annual = { 'total' => '300', 'installments' => [{ 'months' => 3, 'amount' => 100, 'total_amount' => 300 },
                                                    { 'months' => 1, 'amount' => 300, 'total_amount' => 300 }] }

    expect(described_class.de(annual)['faixas'].map { |faixa| faixa.values_at('de', 'ate') }).to eq([[1, 1], [3, 3]])
  end

  it 'mesmo mês com dois totais: indisponível' do
    annual = { 'total' => '300', 'installments' => [{ 'months' => 1, 'amount' => 300, 'total_amount' => 300 },
                                                    { 'months' => 1, 'amount' => 290, 'total_amount' => 290 }] }

    expect(codigo_do_erro { described_class.de(annual) }).to eq('indisponivel')
  end

  it 'mesmo mês repetido com os mesmos valores conta uma vez' do
    parcela = { 'months' => 1, 'amount' => 300, 'total_amount' => 300 }

    expect(described_class.de({ 'total' => '300', 'installments' => [parcela, parcela.dup] })['faixas'].size).to eq(1)
  end

  it 'sem a parcela de 1 mês: indisponível' do
    annual = { 'total' => '300', 'installments' => [{ 'months' => 2, 'amount' => 150, 'total_amount' => 300 }] }

    expect(codigo_do_erro { described_class.de(annual) }).to eq('indisponivel')
  end

  it 'sem total ou com valor que não é número: indisponível' do
    sem_total = { 'installments' => [{ 'months' => 1, 'amount' => 300, 'total_amount' => 300 }] }
    estranho = { 'total' => '300', 'installments' => [{ 'months' => 1, 'amount' => 'x', 'total_amount' => 300 }] }

    expect(codigo_do_erro { described_class.de(sem_total) }).to eq('indisponivel')
    expect(codigo_do_erro { described_class.de(estranho) }).to eq('indisponivel')
  end
end
