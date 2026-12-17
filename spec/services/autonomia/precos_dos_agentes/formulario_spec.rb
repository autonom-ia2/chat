require 'rails_helper'

# #3719, PR 5a: o formulário da página "Preços dos agentes". Caminho do dinheiro: o que a pessoa digita vira o preço de
# quem começar depois; valor torto nunca é gravado, e salvar passa pelo model (a saída do 0 dispara).
RSpec.describe Autonomia::PrecosDosAgentes::Formulario do
  let(:config) { Autonomia::PrecosDosAgentes::CONFIG }
  let(:universal) { 'seguro_viagem_universal' }
  let(:justos) { 'seguro_auto_justos' }
  let(:cotacao) { 'agente_de_cotacao' }

  before { GlobalConfig.clear_cache(config) }
  after { GlobalConfig.clear_cache(config) }

  def configurar(valor)
    InstallationConfig.create!(name: config, value: valor, locked: false)
    GlobalConfig.clear_cache(config)
  end

  def gravado
    Autonomia::PrecosDosAgentes.ler(InstallationConfig.find_by(name: config)&.value)
  end

  def envio(campos)
    campos.transform_values { |valores| { 'preco' => '', 'dias' => '', 'oferta' => '1' }.merge(valores) }
  end

  describe '.centavos (o preço em reais, como a pessoa digita)' do
    it 'lê reais com vírgula e ponto de milhar' do
      expect(described_class.centavos('0')).to eq([0, nil])
      expect(described_class.centavos('0,00')).to eq([0, nil])
      expect(described_class.centavos('297,00')).to eq([29_700, nil])
      expect(described_class.centavos('R$ 297,5')).to eq([29_750, nil])
      expect(described_class.centavos('1.000.000,00')).to eq([100_000_000, nil])
      expect(described_class.centavos('21.474.836,47')).to eq([2_147_483_647, nil])
    end

    it 'vazio é o padrão' do
      expect(described_class.centavos('  ')).to eq([nil, nil])
    end

    it 'recusa com o motivo: acima do teto, negativo, texto, ponto como vírgula, centavos demais' do
      expect(described_class.centavos('21.474.836,48')).to eq([nil, :teto])
      expect(described_class.centavos('-1,00')).to eq([nil, :negativo])
      expect(described_class.centavos('duzentos')).to eq([nil, :formato])
      expect(described_class.centavos('297.50')).to eq([nil, :formato])
      expect(described_class.centavos('297,505')).to eq([nil, :formato])
      expect(described_class.centavos('1,2,3')).to eq([nil, :formato])
      expect(described_class.centavos(',')).to eq([nil, :formato])
    end
  end

  describe '.dias' do
    it 'de 0 a 3650; fora disso ou texto, o motivo' do
      expect(described_class.dias('0')).to eq([0, nil])
      expect(described_class.dias('3650')).to eq([3650, nil])
      expect(described_class.dias('')).to eq([nil, nil])
      expect(described_class.dias('3651')).to eq([nil, :dias_faixa])
      expect(described_class.dias('-1')).to eq([nil, :dias_faixa])
      expect(described_class.dias('7,5')).to eq([nil, :dias_formato])
      expect(described_class.dias('sete')).to eq([nil, :dias_formato])
    end
  end

  it 'sem configuração: as cinco linhas no padrão do código, com o campo cheio do valor em vigor' do
    linhas = described_class.new.linhas

    expect(linhas.map(&:agente)).to eq([cotacao, universal, justos, 'seguro_garantia_akad', 'prospeccao'])
    expect(linhas.map(&:preco)).to eq(%w[497,00 197,00 197,00 197,00 47,00])
    expect(linhas).to all(have_attributes(dias: '7', erros: {}, preco_padrao?: true, sem_cobranca?: false))
    expect(linhas.map { |linha| linha.fora_do_padrao?(:preco) }).to all(be_falsey)
    expect(linhas.first.oferta).to be(false)
  end

  it 'mostra o que está gravado, em reais' do
    configurar(universal => { 'preco_mensal_centavos' => 123_456_789, 'dias_gratis' => 3 })

    linha = described_class.new.linhas.find { |item| item.agente == universal }
    expect(linha).to have_attributes(preco: '1.234.567,89', dias: '3', oferta: true, preco_padrao?: false)
    expect(linha.vigente).to have_attributes(preco_mensal_centavos: 123_456_789, dias_gratis: 3)
    expect([linha.fora_do_padrao?(:preco), linha.fora_do_padrao?(:dias)]).to eq([true, true])
  end

  it 'preço 0 gravado: a linha está sem cobrança' do
    configurar(universal => { 'preco_mensal_centavos' => 0 })

    expect(described_class.new.linhas.find { |item| item.agente == universal }).to have_attributes(preco: '0,00', sem_cobranca?: true)
  end

  it 'campo vazio ou igual ao padrão volta ao padrão: o JSON guarda só o que muda, e tudo no padrão grava vazio' do
    configurar(universal => { 'preco_mensal_centavos' => 29_700, 'dias_gratis' => 3 }, justos => { 'dias_gratis' => 14 })
    formulario = described_class.new

    expect(formulario.receber(envio(universal => { 'preco' => '297,00', 'dias' => '7' }, justos => { 'preco' => '197,00' }))).to be(true)
    expect(JSON.parse(formulario.novo_valor)).to eq(universal => { 'preco_mensal_centavos' => 29_700 })

    formulario.receber(envio(universal => {}, justos => {}))
    expect(formulario.novo_valor).to be_nil
  end

  it 'a oferta só é gravada quando difere do padrão' do
    formulario = described_class.new
    formulario.receber(envio(cotacao => { 'oferta' => '1' }, universal => { 'oferta' => '0' }, justos => {}))

    expect(JSON.parse(formulario.novo_valor)).to eq(cotacao => { 'oferta_ligada' => true }, universal => { 'oferta_ligada' => false })
  end

  it 'agente fora da lista e campo que a página não edita ficam como estavam' do
    configurar('agente_antigo' => { 'preco_mensal_centavos' => 1 }, universal => { 'moeda' => 'BRL', 'dias_gratis' => 3 })
    formulario = described_class.new
    formulario.receber(envio(universal => { 'dias' => '5' }))

    expect(JSON.parse(formulario.novo_valor)).to eq('agente_antigo' => { 'preco_mensal_centavos' => 1 },
                                                    universal => { 'moeda' => 'BRL', 'dias_gratis' => 5 })
  end

  it 'valor torto: o erro fica na linha e nada é gravável' do
    formulario = described_class.new

    expect(formulario.receber(envio(universal => { 'preco' => '-5', 'dias' => '4000' }, justos => { 'preco' => 'abc' }))).to be(false)
    erros = formulario.linhas.to_h { |linha| [linha.agente, linha.erros] }
    expect(erros).to eq(cotacao => {}, universal => { preco: :negativo, dias: :dias_faixa }, justos => { preco: :formato },
                        'seguro_garantia_akad' => {}, 'prospeccao' => {})
    expect(formulario.linhas.find { |linha| linha.agente == universal }.preco).to eq('-5')
  end

  it 'salvar passa pelo model: grava o JSON e dispara a saída do 0' do
    configurar(universal => { 'preco_mensal_centavos' => 0 })
    zerado = Autonomia::PlanoDeAgente.create!(account: create(:account), agente: universal, preco_mensal_centavos: 0, moeda: 'BRL',
                                              dias_gratis: 7, gratis_desde: 3.days.ago, origem: 'contratacao')
    formulario = described_class.new
    formulario.receber(envio(universal => { 'preco' => '297,00', 'dias' => '3' }))

    previa = formulario.previa
    expect(previa.keys).to eq([universal])
    expect(previa[universal]).to include(planos: 1, liberados: 0)
    expect(previa[universal][:preco]).to have_attributes(preco_mensal_centavos: 29_700, dias_gratis: 3)
    expect(Autonomia::PlanoDeAgente.find(zerado.id).preco_mensal_centavos).to eq(0)

    formulario.salvar!

    expect(gravado).to eq(universal => { 'preco_mensal_centavos' => 29_700, 'dias_gratis' => 3 })
    expect(zerado.reload).to have_attributes(preco_mensal_centavos: 29_700, dias_gratis: 3)
    expect(Autonomia::PrecosDosAgentes.de(universal).preco_mensal_centavos).to eq(29_700)
  end

  it 'sem configuração gravada, salvar cria a configuração editável' do
    formulario = described_class.new
    formulario.receber(envio(justos => { 'preco' => '249,00' }))
    formulario.salvar!

    registro = InstallationConfig.find_by(name: config)
    expect(registro.locked).to be(false)
    expect(gravado).to eq(justos => { 'preco_mensal_centavos' => 24_900 })
  end

  it 'JSON quebrado na configuração: a página abre nos padrões, avisa, e salvar grava no lugar' do
    configurar('{ quebrado')
    formulario = described_class.new

    expect(formulario.config_quebrada?).to be(true)
    expect(formulario.linhas).to all(have_attributes(preco_padrao?: true))
    formulario.receber(envio(justos => { 'dias' => '10' }))
    expect(formulario.previa).to eq({})
    formulario.salvar!
    expect(gravado).to eq(justos => { 'dias_gratis' => 10 })
  end

  it 'a assinatura muda quando muda o que vai gravar ou o que estava gravado' do
    primeiro = described_class.new
    primeiro.receber(envio(justos => { 'preco' => '249,00' }))
    igual = described_class.new
    igual.receber(envio(justos => { 'preco' => '249,00' }))
    outro = described_class.new
    outro.receber(envio(justos => { 'preco' => '250,00' }))

    expect(igual.assinatura).to eq(primeiro.assinatura)
    expect(outro.assinatura).not_to eq(primeiro.assinatura)

    configurar(cotacao => { 'dias_gratis' => 1 })
    depois = described_class.new
    depois.receber(envio(justos => { 'preco' => '249,00' }))
    expect(depois.assinatura).not_to eq(primeiro.assinatura)
  end
end
