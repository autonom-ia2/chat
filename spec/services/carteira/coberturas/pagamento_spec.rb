require 'rails_helper'

# #4146 — as parcelas, a forma de pagamento e o corretor que o modelo leu no PDF, conferidos na página. O modelo é um dublê; nenhuma
# chamada paga sai daqui. Os dados são fictícios.
RSpec.describe Carteira::Coberturas::Pagamento, :aggregate_failures do
  let(:account) { conta_com_carteira }
  let(:cliente) { instance_double(Crm::Ai::ResponsesClient) }

  before { allow(Carteira::Coberturas).to receive(:liberada?).and_return(true) }

  def parcela(vencimento, centavos, trecho = nil)
    { 'vencimento' => vencimento, 'valor_centavos' => centavos, 'trecho' => trecho, 'pagina' => 1 }
  end

  def ler(texto, *parcelas, **resto)
    vazia = { numero: nil, fim_vigencia: nil, endosso: false, quantidade: nil, valor_de_cada_centavos: nil, trecho: nil, pagina: nil, forma: nil,
              corretor_nome: nil, corretor_susep: nil, outros_segurados: false }
    allow(cliente).to receive(:create).and_return({ text: { **vazia, parcelas: parcelas, **resto }.to_json, usage: {} })
    pagina = Carteira::Leitor::Paginas::Pagina.new(numero: 1, texto: texto)
    described_class.new(account: account, cliente: cliente).call([pagina])['pagamento']
  end

  it 'guarda cada parcela com o valor e o vencimento escritos no trecho dela, por ordem de vencimento' do
    texto = "Parcelas: 3 Cartão de crédito\n1 12/11/2026 R$ 260,00\n2 12/12/2026 R$ 240,00\n3 12/01/2027 R$ 240,00\n" \
            'Corretora Amostra SUSEP 10.2030405'
    lido = ler(texto, parcela('2026-12-12', 24_000, '2 12/12/2026 R$ 240,00'), parcela('2026-11-12', 26_000, '1 12/11/2026 R$ 260,00'),
               parcela('2027-01-12', 24_000, '3 12/01/2027 R$ 240,00'),
               quantidade: 3, trecho: 'Parcelas: 3', pagina: 1, forma: 'Cartão de crédito', corretor_nome: 'Corretora Amostra',
               corretor_susep: '10.2030405')

    expect(lido).to eq('parcelas' => [{ 'vencimento' => '2026-11-12', 'valor_centavos' => 26_000 },
                                      { 'vencimento' => '2026-12-12', 'valor_centavos' => 24_000 },
                                      { 'vencimento' => '2027-01-12', 'valor_centavos' => 24_000 }],
                       'quantidade' => 3, 'forma' => 'Cartão de crédito', 'corretor' => { 'nome' => 'Corretora Amostra', 'susep' => '10.2030405' })
  end

  it 'a parcela com valor ou data que não está no trecho, ou com o vencimento de outra no meio, não entra, e a lista avisa' do
    texto = '1 12/11/2026 R$ 260,00 2 12/12/2026 R$ 240,00 3 12/01/2027 R$ 230,00'
    lido = ler(texto, parcela('2026-11-12', 26_000, '1 12/11/2026 R$ 260,00'), parcela('2026-12-12', 99_900, '2 12/12/2026 R$ 240,00'),
               parcela('2027-01-12', 24_000, '2 12/12/2026 R$ 240,00 3 12/01/2027 R$ 230,00'))

    expect(lido).to eq('parcelas' => [{ 'vencimento' => '2026-11-12', 'valor_centavos' => 26_000 }], 'incompleta' => true)
  end

  it 'a tabela que o PDF entrega coluna por coluna vale quando todas têm o mesmo valor' do
    colunas = "Vencimento\n12/11/2026\n12/12/2026\nValor\nR$ 240,00\nR$ 240,00"
    iguais = [parcela('2026-11-12', 24_000, '12/11/2026 R$ 240,00'), parcela('2026-12-12', 24_000)]

    expect(ler(colunas, *iguais)).to eq('parcelas' => iguais.map { |uma| uma.slice('vencimento', 'valor_centavos') }, 'quantidade' => 2)
    expect(ler(colunas, iguais.first, parcela('2026-12-12', 25_000))).to eq({})
  end

  it 'só a quantidade e o valor de cada uma, quando a apólice não lista os vencimentos' do
    texto = 'Prêmio total R$ 2.459,00 em 10x de R$ 245,90 no boleto'
    dez = { quantidade: 10, valor_de_cada_centavos: 24_590, trecho: '10x de R$ 245,90', pagina: 1 }

    expect(ler(texto, **dez)).to eq('quantidade' => 10, 'valor_de_cada_centavos' => 24_590)
    expect(ler(texto, **dez, valor_de_cada_centavos: 245_900)).to eq('quantidade' => 10)
    expect(ler(texto, **dez, quantidade: 12)).to eq({})
    ao_lado_do_total = 'Prêmio total: R$ 2.874,60                  Pagamento: 6 parcelas de R$ 479,10'
    seis = { quantidade: 6, valor_de_cada_centavos: 47_910, trecho: '6 parcelas de R$ 479,10', pagina: 1 }
    expect(ler(ao_lado_do_total, **seis)).to eq('quantidade' => 6, 'valor_de_cada_centavos' => 47_910)
    a_vista = ler('Pagamento à vista no Pix', quantidade: 1, trecho: 'Pagamento à vista', pagina: 1, forma: 'Pix')
    expect(a_vista).to eq('quantidade' => 1, 'forma' => 'Pix')
  end

  it 'a quantidade que não bate com a lista deixa o aviso, e o que não está escrito não entra' do
    texto = "Parcelas: 04\n1 12/11/2026 R$ 260,00"
    quatro = { quantidade: 4, trecho: 'Parcelas: 04', pagina: 1, forma: 'Débito em conta', corretor_nome: 'Outra Corretora' }
    lido = ler(texto, parcela('2026-11-12', 26_000, '1 12/11/2026 R$ 260,00'), **quatro)

    expect(lido).to eq('parcelas' => [{ 'vencimento' => '2026-11-12', 'valor_centavos' => 26_000 }], 'quantidade' => 4, 'incompleta' => true)
  end

  it 'duas parcelas no mesmo dia com valores diferentes: nenhuma fica' do
    lido = ler('12/11/2026 R$ 260,00 ou 12/11/2026 R$ 240,00 e 12/12/2026 R$ 250,00',
               parcela('2026-11-12', 26_000, '12/11/2026 R$ 260,00'), parcela('2026-11-12', 24_000, '12/11/2026 R$ 240,00'),
               parcela('2026-12-12', 25_000, '12/12/2026 R$ 250,00'))

    expect(lido).to eq('parcelas' => [{ 'vencimento' => '2026-12-12', 'valor_centavos' => 25_000 }], 'incompleta' => true)
  end

  it 'do endosso só fica o corretor: as parcelas dele são só do que mudou' do
    lido = ler('12/11/2026 R$ 60,00 Corretora Amostra', parcela('2026-11-12', 6_000, '12/11/2026 R$ 60,00'), endosso: true,
                                                                                                             corretor_nome: 'Corretora Amostra')

    expect(lido).to eq('corretor' => { 'nome' => 'Corretora Amostra' })
  end

  it 'o valor de uma parcela repetido pelo modelo na outra não passa por valor igual' do
    texto = "1 12/11/2026 R$ 300,00\n2 12/12/2026 R$ 250,00"
    lido = ler(texto, parcela('2026-11-12', 25_000, '1 12/11/2026 R$ 300,00'), parcela('2026-12-12', 25_000, '2 12/12/2026 R$ 250,00'))

    expect(lido).to eq('parcelas' => [{ 'vencimento' => '2026-12-12', 'valor_centavos' => 25_000 }], 'incompleta' => true)

    com_franquia = ler("#{texto}\nFranquia R$ 250,00", parcela('2026-11-12', 25_000, '1 12/11/2026 R$ 300,00'),
                       parcela('2026-12-12', 25_000, '2 12/12/2026 R$ 250,00'))
    expect(com_franquia).to eq(lido)
  end

  it 'o valor de uma parcela dito como o de cada uma também não passa' do
    texto = "2 parcelas\n1 12/11/2026 R$ 240,00\n2 12/12/2026 R$ 260,00"
    lido = ler(texto, parcela('2026-11-12', 24_000, '1 12/11/2026 R$ 240,00'), parcela('2026-12-12', 24_000, '2 12/12/2026 R$ 260,00'),
               quantidade: 2, valor_de_cada_centavos: 24_000, trecho: '2 parcelas 1 12/11/2026 R$ 240,00', pagina: 1)

    expect(lido).to include('parcelas' => [{ 'vencimento' => '2026-11-12', 'valor_centavos' => 24_000 }], 'incompleta' => true)

    sem_a_lista = { quantidade: 2, valor_de_cada_centavos: 24_000, pagina: 1 }
    expect(ler(texto, **sem_a_lista, trecho: '2 parcelas 1 12/11/2026 R$ 240,00')).to eq('quantidade' => 2)
    expect(ler('2 parcelas: R$ 240,00 e R$ 260,00', **sem_a_lista, trecho: '2 parcelas: R$ 240,00 e R$ 260,00')).to eq('quantidade' => 2)
    com_o_total = '2x de R$ 240,00, total R$ 480,01'
    expect(ler(com_o_total, **sem_a_lista, trecho: com_o_total)).to eq('quantidade' => 2, 'valor_de_cada_centavos' => 24_000)
  end

  it 'os vencimentos listados ao lado de "2x de R$ 240,00" valem com o valor escrito uma vez só' do
    texto = "2x de R$ 240,00\nVencimentos: 12/11/2026 12/12/2026"
    iguais = [parcela('2026-11-12', 24_000), parcela('2026-12-12', 24_000)]
    lido = ler(texto, *iguais, quantidade: 2, valor_de_cada_centavos: 24_000, trecho: '2x de R$ 240,00', pagina: 1)

    expect(lido).to eq('parcelas' => iguais.map { |uma| uma.slice('vencimento', 'valor_centavos') }, 'quantidade' => 2)
  end

  it 'a apólice sem nada disso volta vazia, e a leitura aparece na Gestão IA como Carteira de seguros' do
    expect(ler('Apólice sem parcelas')).to eq({})
    expect(Crm::Reports::AiUsage.resource_for_feature(described_class::FEATURE)).to eq('Carteira de seguros')
  end

  it 'a resposta que não coube e a fora do esquema não viram pagamento' do
    allow(cliente).to receive(:create).and_return({ text: '{', incomplete_reason: 'max_output_tokens' }, { text: '{}' })
    pagina = Carteira::Leitor::Paginas::Pagina.new(numero: 1, texto: 'x')
    pergunta = described_class.new(account: account, cliente: cliente)

    expect { pergunta.call([pagina]) }.to raise_error(described_class::Cortada)
    expect { pergunta.call([pagina]) }.to raise_error(described_class::FalhouPago)
  end
end
