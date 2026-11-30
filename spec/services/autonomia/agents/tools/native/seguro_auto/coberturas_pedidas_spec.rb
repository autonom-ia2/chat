require 'rails_helper'

# #3273 — o servidor escolhe, entre as opções da cotação, a mais próxima do que o cliente pediu. Opções da cotação real
# anonimizada (`spec/fixtures/files/justos/cotacao_v2.json`), achatadas pelo mesmo recorte do cliente HTTP.
RSpec.describe Autonomia::Agents::Tools::Native::SeguroAuto::CoberturasPedidas do
  let(:cotacao) { Autonomia::Seguradoras::Justos::Recortes.cotacao(JSON.parse(file_fixture('justos/cotacao_v2.json').read)) }
  let(:opcoes) { cotacao['opcoes'] }
  let(:completo) { cotacao['plans'].find { |plano| plano['name'] == 'Completo' }['coverages_selected'] }

  def aplicar(pedidos, opcoes: self.opcoes, base: completo)
    described_class.aplicar(opcoes: opcoes, base: base, pedidos: pedidos)
  end

  def sem_opcao(peril, slug = nil)
    opcoes.merge(peril => slug ? opcoes[peril].reject { |opcao| opcao['slug'] == slug } : [])
  end

  it '300 mil de danos materiais vira 250 mil com ajuste dito' do
    selecao, ajustes = aplicar({ 'danos_materiais' => '300' })

    expect(selecao['danos-materiais']).to eq('material-250k')
    expect(ajustes).to eq([{ 'cobertura' => 'danos_materiais', 'pedido' => '300', 'usado' => 'Danos materiais R$ 250 mil' }])
  end

  it '40 mil vira 50 mil' do
    selecao, ajustes = aplicar({ 'danos_materiais' => '40' })

    expect(selecao['danos-materiais']).to eq('material-50k')
    expect(ajustes).to eq([{ 'cobertura' => 'danos_materiais', 'pedido' => '40', 'usado' => 'Danos materiais R$ 50 mil' }])
  end

  it 'valor que existe não é ajuste' do
    selecao, ajustes = aplicar({ 'danos_corporais' => '150' })

    expect(selecao['danos-corporais']).to eq('corporal-150k')
    expect(ajustes).to eq([])
  end

  it 'maximo de carro reserva vira 30 dias' do
    selecao, ajustes = aplicar({ 'carro_reserva' => 'maximo' })

    expect(selecao['backup-car']).to eq('backup-car-30days')
    expect(ajustes).to eq([])
  end

  # #3287: entre duas opções, o preço sai com a de baixo e a de cima vai junto para o agente perguntar.
  it 'carro reserva de 15 dias (a apólice) vira 7 no preço, com os 21 como opcao_acima' do
    selecao, ajustes = aplicar({ 'carro_reserva' => '15' })

    expect(selecao['backup-car']).to eq('backup-car-7days')
    expect(ajustes).to eq([{ 'cobertura' => 'carro_reserva', 'pedido' => '15', 'usado' => 'Carro reserva de 7 dias',
                             'opcao_acima' => 'Carro reserva de 21 dias' }])
  end

  it 'sem opção acima (pedido além da maior) ou com a menor acima do pedido: sem opcao_acima', :aggregate_failures do
    expect(aplicar({ 'carro_reserva' => '60' }).last.first).not_to have_key('opcao_acima')
    expect(aplicar({ 'danos_materiais' => '40' }).last.first).not_to have_key('opcao_acima')
  end

  it 'carro reserva abaixo da menor (3 dias) vira 7, sem opcao_acima' do
    selecao, ajustes = aplicar({ 'carro_reserva' => '3' })

    expect(selecao['backup-car']).to eq('backup-car-7days')
    expect(ajustes).to eq([{ 'cobertura' => 'carro_reserva', 'pedido' => '3', 'usado' => 'Carro reserva de 7 dias' }])
  end

  it 'colisão majorada sem a franquia-10: preço com a só perda total e a básica como opcao_acima' do
    selecao, ajustes = aplicar({ 'colisao' => 'majorada' }, opcoes: sem_opcao('colisao-e-desastres-naturais', 'franquia-10'))

    expect(selecao['colisao-e-desastres-naturais']).to eq('collision-total-loss')
    expect(ajustes.first).to include('cobertura' => 'colisao', 'pedido' => 'majorada', 'usado' => 'Colisão só perda total')
    expect(ajustes.first['opcao_acima']).to start_with('Colisão perda total e parcial, franquia básica')
  end

  it 'franquia básica vira franquia-7.5 e majorada franquia-10' do
    expect(aplicar({ 'colisao' => 'basica' }).first['colisao-e-desastres-naturais']).to eq('franquia-7.5')
    expect(aplicar({ 'colisao' => 'majorada' }).first['colisao-e-desastres-naturais']).to eq('franquia-10')
    expect(aplicar({ 'colisao' => 'perda_total' }).first['colisao-e-desastres-naturais']).to eq('collision-total-loss')
  end

  it 'franquia reduzida indisponível vira básica' do
    selecao, ajustes = aplicar({ 'colisao' => 'reduzida' }, opcoes: sem_opcao('colisao-e-desastres-naturais', 'franquia-5'))

    expect(selecao['colisao-e-desastres-naturais']).to eq('franquia-7.5')
    expect(ajustes).to eq([{ 'cobertura' => 'colisao', 'pedido' => 'reduzida',
                             'usado' => 'Colisão perda total e parcial, franquia básica de R$ 13.194,20' }])
  end

  it 'maximo de colisão é a franquia reduzida' do
    expect(aplicar({ 'colisao' => 'maximo' }, base: {}).first['colisao-e-desastres-naturais']).to eq('franquia-5')
  end

  it 'incêndio só perda total' do
    expect(aplicar({ 'incendio' => 'perda_total' }).first['incendio']).to eq('fire-total-loss')
  end

  it 'vidros false tira a opção' do
    selecao, ajustes = aplicar({ 'vidros' => false })

    expect(completo).to have_key('assistencia-vidros')
    expect(selecao).not_to have_key('assistencia-vidros')
    expect(ajustes).to eq([])
  end

  it 'lataria true põe a opção da cotação' do
    expect(aplicar({ 'lataria' => 'true' }).first['assistencia-lataria-e-pintura']).to eq('assistencia-lataria-e-pintura')
  end

  it 'roubo e furto e assistência 24h sempre presentes' do
    selecao, ajustes = aplicar({ 'vidros' => true }, base: {})

    expect(selecao).to eq('roubo-e-furto' => 'theft-total-loss', 'assistencia-24h' => 'assistencia-24',
                          'assistencia-vidros' => 'assistencia-vidros')
    expect(ajustes).to eq([])
  end

  it 'resto segue a base (Completo)' do
    selecao, = aplicar({ 'danos_materiais' => '300' })

    expect(selecao.except('danos-materiais')).to eq(completo.except('danos-materiais'))
  end

  it 'sem pedido é a base' do
    expect(aplicar(nil)).to eq([completo, []])
  end

  it 'opção que a cotação não tem: ajuste com usado nil' do
    selecao, ajustes = aplicar({ 'residencial' => true }, opcoes: sem_opcao('home-assistance'))

    expect(selecao).not_to have_key('home-assistance')
    expect(ajustes).to eq([{ 'cobertura' => 'residencial', 'pedido' => true, 'usado' => nil,
                             'motivo' => described_class::INDISPONIVEL }])
  end

  it 'valor fora do formato não some: fica o da base e vira ajuste com usado nil' do
    selecao, ajustes = aplicar({ 'danos_morais' => 'muito' })

    expect(selecao['danos-morais']).to eq(completo['danos-morais'])
    expect(ajustes).to eq([{ 'cobertura' => 'danos_morais', 'pedido' => 'muito', 'usado' => nil,
                             'motivo' => described_class::FORA_DO_FORMATO }])
  end

  it 'danos_materiais "100000" fica o da base com motivo fora do formato' do
    selecao, ajustes = aplicar({ 'danos_materiais' => '100000', 'carro_reserva' => '1000' })

    expect(selecao.values_at('danos-materiais', 'backup-car')).to eq(completo.values_at('danos-materiais', 'backup-car'))
    expect(ajustes).to eq([{ 'cobertura' => 'danos_materiais', 'pedido' => '100000', 'usado' => nil, 'motivo' => described_class::FORA_DO_FORMATO },
                           { 'cobertura' => 'carro_reserva', 'pedido' => '1000', 'usado' => nil, 'motivo' => described_class::FORA_DO_FORMATO }])
  end

  it 'slug de carro reserva desconhecido: mantém o da base, ajuste com motivo' do
    novas = opcoes.merge('backup-car' => [{ 'slug' => 'backup-car-15days', 'coverage_amount' => 15, 'deductible' => 0 }])

    selecao, ajustes = aplicar({ 'carro_reserva' => '30' }, opcoes: novas, base: completo.merge('backup-car' => 'backup-car-15days'))

    expect(selecao['backup-car']).to eq('backup-car-15days')
    expect(ajustes).to eq([{ 'cobertura' => 'carro_reserva', 'pedido' => '30', 'usado' => nil, 'motivo' => described_class::OPCAO_NOVA }])
  end

  it 'franquia nova que não está na tabela: mantém a colisão da base' do
    novas = opcoes.merge('colisao-e-desastres-naturais' => [{ 'slug' => 'franquia-2.5', 'coverage_amount' => 0, 'deductible' => 1000 }])

    selecao, ajustes = aplicar({ 'colisao' => 'reduzida' }, opcoes: novas)

    expect(selecao['colisao-e-desastres-naturais']).to eq(completo['colisao-e-desastres-naturais'])
    expect(ajustes.pluck('motivo')).to eq([described_class::OPCAO_NOVA])
  end

  it 'exemplo 10: só o ajuste de danos materiais é dito' do
    selecao, ajustes = aplicar({ 'danos_materiais' => '300', 'colisao' => 'reduzida', 'vidros' => true, 'carro_reserva' => 'maximo' })

    expect(selecao.values_at('danos-materiais', 'colisao-e-desastres-naturais', 'assistencia-vidros', 'backup-car'))
      .to eq(%w[material-250k franquia-5 assistencia-vidros backup-car-30days])
    expect(ajustes.pluck('cobertura')).to eq(['danos_materiais'])
  end

  it 'não muda a base nem as opções recebidas' do
    base = completo.deep_dup.freeze
    antes = opcoes.deep_dup

    aplicar({ 'danos_materiais' => '300', 'vidros' => false }, base: base)

    expect(base).to eq(completo)
    expect(opcoes).to eq(antes)
  end
end
