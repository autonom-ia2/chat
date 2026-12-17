require 'rails_helper'

# #3719, decisões 2 e 17: o preço, os dias grátis e a oferta de cada agente vêm da instalação, com o padrão do código
# para o que a configuração não diz. Caminho do dinheiro: valor torto nunca vira preço.
RSpec.describe Autonomia::PrecosDosAgentes do
  let(:config) { described_class::CONFIG }

  def configurar(valor)
    InstallationConfig.create!(name: config, value: valor)
    GlobalConfig.clear_cache(config)
  end

  before { GlobalConfig.clear_cache(config) }
  # O cache do GlobalConfig mora no Redis e sobrevive ao rollback do exemplo.
  after { GlobalConfig.clear_cache(config) }

  describe 'sem configuração: o padrão do código' do
    it 'o Agente de Cotação: R$ 497,00, 7 dias, oferta desligada' do
      expect(described_class.de('agente_de_cotacao')).to have_attributes(
        agente: 'agente_de_cotacao', preco_mensal_centavos: 49_700, dias_gratis: 7, moeda: 'BRL', oferta_ligada?: false
      )
    end

    it 'os contratados: o preço e os dias do catálogo, oferta ligada (como o catálogo já oferece hoje)' do
      Autonomia::Agents::Contratados::MODELOS.each do |chave, modelo|
        expect(described_class.de(chave)).to have_attributes(
          preco_mensal_centavos: modelo[:preco_mensal_centavos], dias_gratis: modelo[:dias_gratis], moeda: modelo[:moeda],
          oferta_ligada?: true
        )
      end
      expect(described_class.de('seguro_auto_justos')).to have_attributes(preco_mensal_centavos: 19_700, dias_gratis: 7)
    end

    # #3912, decisão 5: R$ 47,00 por mês depois de 7 dias grátis; a oferta nasce desligada, como a da Cotação.
    it 'a Prospecção: R$ 47,00, 7 dias, oferta desligada' do
      expect(described_class.de('prospeccao')).to have_attributes(
        agente: 'prospeccao', preco_mensal_centavos: 4_700, dias_gratis: 7, moeda: 'BRL', oferta_ligada?: false
      )
      expect(described_class.padrao_de('prospeccao').preco_mensal_centavos).to eq(4_700)
    end

    it '.todos traz os cinco agentes, na ordem do plano' do
      expect(described_class.todos.keys)
        .to eq(%w[agente_de_cotacao seguro_viagem_universal seguro_auto_justos seguro_garantia_akad prospeccao])
    end

    it 'agente fora da lista: erro, nunca um preço inventado' do
      expect { described_class.de('outro') }.to raise_error(KeyError)
    end
  end

  it 'a configuração da instalação vale campo a campo; o que ela não diz fica no padrão' do
    configurar('agente_de_cotacao' => { 'preco_mensal_centavos' => 59_900, 'oferta_ligada' => true },
               'seguro_auto_justos' => { 'dias_gratis' => 14 })

    expect(described_class.de('agente_de_cotacao')).to have_attributes(preco_mensal_centavos: 59_900, dias_gratis: 7,
                                                                       oferta_ligada?: true)
    expect(described_class.de('seguro_auto_justos')).to have_attributes(preco_mensal_centavos: 19_700, dias_gratis: 14)
    expect(described_class.de('seguro_viagem_universal')).to have_attributes(preco_mensal_centavos: 19_700, dias_gratis: 7)
  end

  it 'aceita o JSON em texto, como a página de código do super admin grava' do
    configurar('{"seguro_viagem_universal": {"preco_mensal_centavos": 24900, "oferta_ligada": false}}')

    expect(described_class.de('seguro_viagem_universal')).to have_attributes(preco_mensal_centavos: 24_900, oferta_ligada?: false)
  end

  it 'a moeda não é editável' do
    configurar('agente_de_cotacao' => { 'moeda' => 'USD' })

    expect(described_class.de('agente_de_cotacao').moeda).to eq('BRL')
  end

  it 'valor torto cai no padrão: preço negativo ou com centavos quebrados, dias negativos, oferta em texto' do
    configurar('agente_de_cotacao' => { 'preco_mensal_centavos' => -1, 'dias_gratis' => -1, 'oferta_ligada' => 'sim' },
               'seguro_viagem_universal' => { 'preco_mensal_centavos' => 197.5 },
               'seguro_auto_justos' => 'R$ 100')

    expect(described_class.de('agente_de_cotacao')).to have_attributes(preco_mensal_centavos: 49_700, dias_gratis: 7,
                                                                       oferta_ligada?: false)
    expect(described_class.de('seguro_viagem_universal').preco_mensal_centavos).to eq(19_700)
    expect(described_class.de('seguro_auto_justos').preco_mensal_centavos).to eq(19_700)
  end

  it 'preço zero é válido: "Zero = sem cobrança" (no número e no texto)' do
    configurar('agente_de_cotacao' => { 'preco_mensal_centavos' => 0 }, 'seguro_auto_justos' => { 'preco_mensal_centavos' => '0' })

    expect(described_class.de('agente_de_cotacao').preco_mensal_centavos).to eq(0)
    expect(described_class.de('seguro_auto_justos').preco_mensal_centavos).to eq(0)
  end

  it 'preço alto é lido inteiro, sem arredondar nem cair no padrão (R$ 1.000.000,00)' do
    configurar('agente_de_cotacao' => { 'preco_mensal_centavos' => 100_000_000 },
               'seguro_viagem_universal' => { 'preco_mensal_centavos' => '100000000' })

    expect(described_class.de('agente_de_cotacao').preco_mensal_centavos).to eq(100_000_000)
    expect(described_class.de('seguro_viagem_universal').preco_mensal_centavos).to eq(100_000_000)
  end

  # #3719, PR 5a: acima do teto da coluna do plano o valor estouraria a gravação; vale o padrão.
  it 'acima do teto (preço da coluna inteira, 3650 dias) vale o padrão; no teto, o valor' do
    configurar('agente_de_cotacao' => { 'preco_mensal_centavos' => 2_147_483_648, 'dias_gratis' => 3651 },
               'seguro_auto_justos' => { 'preco_mensal_centavos' => 2_147_483_647, 'dias_gratis' => 3650 })

    expect(described_class.de('agente_de_cotacao')).to have_attributes(preco_mensal_centavos: 49_700, dias_gratis: 7)
    expect(described_class.de('seguro_auto_justos')).to have_attributes(preco_mensal_centavos: 2_147_483_647, dias_gratis: 3650)
  end

  it 'zero dias grátis é um valor válido' do
    configurar('seguro_auto_justos' => { 'dias_gratis' => 0 })

    expect(described_class.de('seguro_auto_justos').dias_gratis).to eq(0)
  end

  it 'JSON quebrado ou sem Redis: valem os padrões' do
    configurar('{ quebrado')
    expect(described_class.de('agente_de_cotacao').preco_mensal_centavos).to eq(49_700)

    allow(GlobalConfig).to receive(:get_value).and_raise(Redis::CannotConnectError)
    expect(described_class.de('seguro_auto_justos').preco_mensal_centavos).to eq(19_700)
  end

  it '.padrao_de ignora a configuração (o preço que a tela mostrava antes do #3719)' do
    configurar('seguro_auto_justos' => { 'preco_mensal_centavos' => 29_900 })

    expect(described_class.padrao_de('seguro_auto_justos')).to have_attributes(preco_mensal_centavos: 19_700, dias_gratis: 7)
  end
end
