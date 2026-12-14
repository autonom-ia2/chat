require 'rails_helper'

# #3273 — o rótulo de cada cobertura sai do valor da opção e das nossas tabelas, nunca da `description` da cotação (que
# nasce mensal: "1x por mes"). Opções da cotação real anonimizada.
RSpec.describe Autonomia::Agents::Tools::Native::SeguroAuto::RotulosDoAuto do
  let(:cotacao) { Autonomia::Seguradoras::Justos::Recortes.cotacao(JSON.parse(file_fixture('justos/cotacao_v2.json').read)) }
  let(:opcoes) { cotacao['opcoes'] }
  let(:completo) { cotacao['plans'].find { |plano| plano['name'] == 'Completo' }['coverages_selected'] }

  it 'Completo na ordem de leitura, com valores e franquia em reais' do
    expect(described_class.da_selecao(completo, opcoes)).to eq(
      ['Roubo e furto', 'Colisão perda total e parcial, franquia reduzida de R$ 7.596,55', 'Incêndio perda total e parcial',
       'Danos materiais R$ 100 mil', 'Danos corporais R$ 100 mil', 'Danos morais R$ 10 mil', 'Morte e invalidez R$ 5 mil',
       'Carro reserva de 7 dias', 'Assistência de vidros', 'Assistência 24h']
    )
  end

  it 'assistência descrita sem "1 por mês"' do
    selecao = { 'assistencia-lataria-e-pintura' => 'assistencia-lataria-e-pintura',
                'assistencia-contra-buracos' => 'assistencia-contra-buracos', 'home-assistance' => 'home-assistance-option' }

    rotulos = described_class.da_selecao(selecao, opcoes)

    expect(rotulos).to eq(['Assistência de lataria e pintura (franquia de R$ 185,00)',
                           'Assistência contra buracos (franquia de R$ 130,00)', 'Assistência residencial'])
    expect(rotulos.join(' ')).not_to include('1x', 'por mes', 'por mês')
  end

  it 'colisão só perda total sem franquia; franquia básica arredondada a centavos' do
    expect(described_class.da_selecao({ 'colisao-e-desastres-naturais' => 'collision-total-loss' }, opcoes))
      .to eq(['Colisão só perda total'])
    expect(described_class.da_selecao({ 'colisao-e-desastres-naturais' => 'franquia-7.5' }, opcoes))
      .to eq(['Colisão perda total e parcial, franquia básica de R$ 13.194,20'])
  end

  it 'slug ou peril que não conhecemos fica de fora, sem mostrar slug' do
    selecao = { 'danos-materiais' => 'material-999k', 'peril-novo' => 'opcao-nova', 'roubo-e-furto' => 'theft-total-loss' }

    expect(described_class.da_selecao(selecao, opcoes)).to eq(['Roubo e furto'])
  end

  it 'sem_rotulo devolve peril e slug que ficaram fora da lista, para o chamador rastrear' do
    com_15_dias = opcoes.merge('backup-car' => opcoes['backup-car'] + [{ 'slug' => 'backup-car-15days', 'coverage_amount' => 15 }])
    selecao = { 'roubo-e-furto' => 'theft-total-loss', 'backup-car' => 'backup-car-15days', 'peril-novo' => 'opcao-nova',
                'danos-materiais' => 'material-999k' }

    expect(described_class.da_selecao(selecao, com_15_dias)).to eq(['Roubo e furto'])
    expect(described_class.sem_rotulo(selecao, com_15_dias)).to eq(
      [{ 'peril' => 'backup-car', 'slug' => 'backup-car-15days' }, { 'peril' => 'peril-novo', 'slug' => 'opcao-nova' },
       { 'peril' => 'danos-materiais', 'slug' => 'material-999k' }]
    )
    expect(described_class.sem_rotulo(completo, opcoes)).to eq([])
  end

  it 'valor que não fecha em mil sai em reais' do
    expect(described_class.da_opcao('danos-morais', { 'slug' => 'moral-2500', 'coverage_amount' => 2500 }))
      .to eq('Danos morais R$ 2.500,00')
  end
end
