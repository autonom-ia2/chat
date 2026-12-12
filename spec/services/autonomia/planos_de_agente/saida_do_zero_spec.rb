require 'rails_helper'

# #3719, decisão do Rodrigo de 12/12: "(b) Só enquanto zerado". O plano gravado com o preço 0 segue a instalação: quando
# ela sai do 0, ele passa ao preço e aos dias de agora, com os dias grátis contados dali. CAMINHO DO DINHEIRO.
RSpec.describe Autonomia::PlanosDeAgente::SaidaDoZero do
  let(:config) { Autonomia::PrecosDosAgentes::CONFIG }
  let(:chave) { 'seguro_viagem_universal' }
  let(:outro) { 'seguro_auto_justos' }
  let(:account) { create(:account) }
  let(:sao_paulo) { ActiveSupport::TimeZone['America/Sao_Paulo'] }
  # 02/11 07:00 em São Paulo: contratou com o 0. A instalação sai do 0 em 20/11 15:00 em São Paulo.
  let(:contratou) { sao_paulo.local(2026, 11, 2, 7) }
  let(:saiu) { sao_paulo.local(2026, 11, 20, 15) }

  before { GlobalConfig.clear_cache(config) }
  after { GlobalConfig.clear_cache(config) }

  def configurar(valor)
    registro = InstallationConfig.find_by(name: config)
    registro ? registro.update!(value: valor) : InstallationConfig.create!(name: config, value: valor)
    GlobalConfig.clear_cache(config)
  end

  def plano(conta: account, agente: chave, **mudancas)
    Autonomia::PlanoDeAgente.create!({ account: conta, agente: agente, preco_mensal_centavos: 0, moeda: 'BRL', dias_gratis: 7,
                                       gratis_desde: contratou, origem: 'contratacao' }.merge(mudancas))
  end

  def estado_em(momento) = Autonomia::Agents::Contratados::Gratis.estado(account, chave, agora: momento)

  it 'contratar durante o 0 grava o plano com preço 0, e ele fica sem cobrança' do
    configurar(chave => { 'preco_mensal_centavos' => 0 })
    gravado = Autonomia::PlanosDeAgente.comecar!(account: account, agente: chave, origem: 'contratacao', gratis_desde: contratou)

    expect(gravado.preco_mensal_centavos).to eq(0)
    expect(estado_em(contratou + 60.days)).to have_attributes(situacao: 'liberado', dias_restantes: nil)
  end

  it 'sai do 0 para R$ 297: o preço e os dias de agora, com os dias grátis contados da saída' do
    configurar(chave => { 'preco_mensal_centavos' => 0 })
    zerado = plano

    travel_to(saiu) { configurar(chave => { 'preco_mensal_centavos' => 29_700, 'dias_gratis' => 3 }) }

    expect(zerado.reload).to have_attributes(preco_mensal_centavos: 29_700, dias_gratis: 3, origem: 'contratacao')
    expect(zerado.gratis_desde).to be_within(1.second).of(saiu)
    expect(estado_em(saiu)).to have_attributes(situacao: 'gratis', dias_restantes: 3)
    expect(estado_em(sao_paulo.local(2026, 11, 23, 23, 59, 59))).to have_attributes(situacao: 'gratis', dias_restantes: 0)
    expect(estado_em(sao_paulo.local(2026, 11, 24, 0, 0, 0))).to be_pausado
  end

  it 'a tela sabe que o plano saiu do 0 (para a faixa explicar por que a cobrança começou)' do
    agente = Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'sdr', instruction: 'retrato',
                                              config: { 'contratado' => { 'modelo' => chave } })
    agente.update_columns(created_at: contratou) # rubocop:disable Rails/SkipsModelValidations
    configurar(chave => { 'preco_mensal_centavos' => 0 })
    plano
    gratis = Autonomia::Agents::Contratados::Gratis

    travel_to(contratou + 1.day) do
      expect(gratis.para_tela(account, chave)).to include('situacao' => 'liberado', 'liberado_por' => 'preco_zero', 'saiu_do_zero' => false)
    end
    travel_to(saiu) { configurar(chave => { 'preco_mensal_centavos' => 29_700 }) }
    travel_to(saiu) do
      expect(gratis.para_tela(account, chave)).to include('situacao' => 'gratis', 'preco_mensal_centavos' => 29_700,
                                                          'liberado_por' => nil, 'saiu_do_zero' => true)
    end
  end

  it 'sai do 0 com 0 dias grátis: grátis até a meia-noite, pausa no dia seguinte ("No dia seguinte")' do
    configurar(chave => { 'preco_mensal_centavos' => 0 })
    plano

    travel_to(saiu) { configurar(chave => { 'preco_mensal_centavos' => 19_700, 'dias_gratis' => 0 }) }

    expect(estado_em(saiu)).to have_attributes(situacao: 'gratis', dias_restantes: 0)
    expect(estado_em(sao_paulo.local(2026, 11, 20, 23, 59, 59))).to have_attributes(situacao: 'gratis', dias_restantes: 0)
    expect(estado_em(sao_paulo.local(2026, 11, 21, 0, 0, 0))).to be_pausado
  end

  it 'o save que segue em 0 (mudou só os dias) não toca em nada' do
    configurar(chave => { 'preco_mensal_centavos' => 0 })
    zerado = plano

    configurar(chave => { 'preco_mensal_centavos' => 0, 'dias_gratis' => 14 })

    expect(zerado.reload).to have_attributes(preco_mensal_centavos: 0, dias_gratis: 7)
    expect(zerado.gratis_desde).to be_within(1.second).of(contratou)
  end

  it 'plano com preço maior que 0 não muda' do
    configurar(chave => { 'preco_mensal_centavos' => 0 })
    pago = plano(preco_mensal_centavos: 19_700)

    travel_to(saiu) { configurar(chave => { 'preco_mensal_centavos' => 29_700 }) }

    expect(pago.reload).to have_attributes(preco_mensal_centavos: 19_700, dias_gratis: 7)
    expect(pago.gratis_desde).to be_within(1.second).of(contratou)
  end

  it 'plano liberado pelo super admin recebe o preço e segue liberado; desligada a liberação, vale o preço, não o 0' do
    configurar(chave => { 'preco_mensal_centavos' => 0 })
    liberado = plano(liberado: true, origem: 'super_admin')

    travel_to(saiu) { configurar(chave => { 'preco_mensal_centavos' => 29_700 }) }

    expect(liberado.reload).to have_attributes(preco_mensal_centavos: 29_700, liberado: true)
    expect(estado_em(saiu + 30.days)).to have_attributes(situacao: 'liberado')
    liberado.update!(liberado: false)
    expect(estado_em(saiu + 30.days)).to be_pausado
  end

  it 'o save que muda só o agente A não toca nos planos 0 do agente B' do
    configurar(chave => { 'preco_mensal_centavos' => 0 }, outro => { 'preco_mensal_centavos' => 0 })
    plano
    do_outro = plano(agente: outro)

    travel_to(saiu) do
      configurar(chave => { 'preco_mensal_centavos' => 29_700 }, outro => { 'preco_mensal_centavos' => 0 })
    end

    expect(do_outro.reload).to have_attributes(preco_mensal_centavos: 0, dias_gratis: 7)
    expect(do_outro.gratis_desde).to be_within(1.second).of(contratou)
  end

  it 'agente que já estava acima de 0 não é tocado, mesmo com um plano 0 perdido (o SQL do runbook resolve)' do
    configurar(outro => { 'preco_mensal_centavos' => 0 })
    perdido = plano(agente: chave)

    configurar(outro => { 'preco_mensal_centavos' => 29_700 })

    expect(perdido.reload.preco_mensal_centavos).to eq(0)
  end

  it 'a leitura nunca grava: com a instalação fora do 0 sem passar pelo save, o estado só lê' do
    configurar(chave => { 'preco_mensal_centavos' => 0 })
    zerado = plano
    # Como um UPDATE direto no banco: a configuração muda sem o save do Rails.
    fora_do_zero = { value: { chave => { 'preco_mensal_centavos' => 29_700 } } }.with_indifferent_access
    InstallationConfig.find_by(name: config).update_column(:serialized_value, fora_do_zero) # rubocop:disable Rails/SkipsModelValidations
    GlobalConfig.clear_cache(config)

    escritas = []
    contar = ->(*, dados) { escritas << dados[:sql] if dados[:sql].lstrip.upcase.start_with?('INSERT', 'UPDATE', 'DELETE') }
    ActiveSupport::Notifications.subscribed(contar, 'sql.active_record') do
      estado_em(saiu)
      Autonomia::Agents::Contratados::Gratis.para_tela(account, chave)
    end

    expect(escritas).to be_empty
    expect(zerado.reload.preco_mensal_centavos).to eq(0)
  end

  it 'JSON quebrado no valor novo: nada muda e o save segue' do
    configurar(chave => { 'preco_mensal_centavos' => 0 })
    zerado = plano

    expect { configurar('{ quebrado') }.not_to raise_error
    expect(zerado.reload.preco_mensal_centavos).to eq(0)
  end

  # #3719 PR 5a: com o antes ilegível não há como saber se estava no 0; o plano com preço 0 não pode ficar preso grátis.
  it 'JSON quebrado no valor antigo: salvar com preço sai do 0 quem ainda tem plano com preço 0' do
    configurar(chave => { 'preco_mensal_centavos' => 0 })
    zerado = plano
    configurar('{ quebrado')

    travel_to(saiu) { configurar(chave => { 'preco_mensal_centavos' => 29_700, 'dias_gratis' => 3 }) }

    expect(zerado.reload).to have_attributes(preco_mensal_centavos: 29_700, dias_gratis: 3, gratis_desde: saiu)
    expect(described_class.previa(antes: '{ quebrado', depois: { outro => { 'preco_mensal_centavos' => 100 } })).to eq({})
  end

  it 'outra configuração da instalação não passa pelo serviço' do
    allow(described_class).to receive(:aplicar)

    InstallationConfig.create!(name: 'AUTONOMIA_OUTRA_CONFIG_DE_TESTE', value: 'x')

    expect(described_class).not_to have_received(:aplicar)
  end
end
