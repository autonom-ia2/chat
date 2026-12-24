require 'rails_helper'

# #4184 — a pergunta do cliente procurada no texto da apólice, e a conferência do trecho na página. O modelo é um dublê; nenhuma chamada
# paga sai daqui. Os dados são fictícios.
RSpec.describe Carteira::Coberturas::Procura, :aggregate_failures do
  let(:account) { conta_com_carteira }
  let(:apolice) do
    create(:carteira_apolice, account: account, dono_documento: '12345678909', numero: 'EX-2026.001234', numero_chave: 'EX2026001234',
                              fim_vigencia: '2027-11-12')
  end
  let(:cliente) { instance_double(Crm::Ai::ResponsesClient) }
  let(:lidas) { { 'linhas' => [{ 'nome' => 'Vidros', 'contratada' => true }], 'pagamento' => {}, 'so_dele' => true } }
  let(:aviso) { "15.1. O sinistro deve ser comunicado\nassim que ocorrer, em até 7 dias corri-\ndos da data da ocorrência." }

  before { allow(Carteira::Coberturas).to receive(:liberada?).and_return(true) }

  def com_o_texto(*paginas, inteiro: true, guardado: lidas)
    guardar_pdf_na(apolice)
    Carteira::Coberturas.gravar(apolice, coberturas: guardado, coberturas_do_pdf: apolice.pdf.blob_id)
    lido = paginas.map.with_index(1) { |texto, numero| Carteira::Leitor::Paginas::Pagina.new(numero: numero, texto: texto) }
    allow(Carteira::TextoDoPdf).to receive_messages(serve?: true, de: Carteira::TextoDoPdf::Texto.new(lido, inteiro))
  end

  # respostas: uma lista de trechos para cada chamada. Cada trecho: [texto, página, é deste seguro?].
  def responde(*respostas, **dados)
    textos = respostas.map do |trechos|
      lista = trechos.map { |trecho, pagina, dele| { trecho: trecho, pagina: pagina || 1, do_seguro: dele != false } }
      { text: { numero: nil, fim_vigencia: nil, **dados, trechos: lista }.to_json, usage: {} }
    end
    allow(cliente).to receive(:create).and_return(*textos)
  end

  def procurar(pergunta = 'até quando aviso da batida?') = described_class.new(apolice, cliente: cliente).call(pergunta)

  def trechos = procurar&.trechos&.pluck('trecho')

  it 'manda a pergunta e as páginas, e devolve o trecho, a página e se é deste seguro' do
    com_o_texto('Capa da apólice', aviso)
    responde([['em até 7 dias corridos da data da ocorrência', 2], ['Capa da apólice', 1, false]])

    expect(procurar.trechos).to eq([{ 'trecho' => 'em até 7 dias corridos da data da ocorrência', 'pagina' => 2, 'do_seguro' => true },
                                    { 'trecho' => 'Capa da apólice', 'pagina' => 1, 'do_seguro' => false }])
    expect(cliente).to have_received(:create).once do |**pedido|
      entrada = JSON.parse(pedido[:input])
      expect(entrada).to include('pergunta' => 'até quando aviso da batida?', 'segurado_documento' => '12345678909')
      expect(entrada['paginas'].pluck('numero')).to eq([1, 2])
      expect(pedido).to include(schema: described_class::SCHEMA, timeout: described_class::TIMEOUT)
    end
  end

  describe 'a conferência' do
    # página => { trecho => confere? }
    {
      "em até 7 dias corri-\ndos da  ocorrência" => { 'em ate 7 dias corridos da ocorrencia' => true,
                                                      'em até 17 dias corridos da ocorrência' => false,
                                                      'em até dias corridos da ocorrência' => false },
      'Danos: 150.000,00 para danos morais e 50.000,00 por morte' => { '50.000,00 para danos morais' => false, '50.000,00 por morte' => true,
                                                                       '150.000,00 para danos morais' => true },
      'Vale até 10/12/2027. Linha 20.' => { 'Vale até 10/12/20' => false, 'Vale até 10/12/2027' => true, 'Vale até 11/12/2027' => false },
      'Franquia de R$ 1. 390,00 por evento' => { 'Franquia de R$ 1.390,00 por evento' => true, 'Franquia de R$ 390,00 por evento' => false },
      "Assistência: 0800\n000 4030 (24 horas)" => { 'Assistência: 0800 000 4030' => true, 'Assistência: 0800 000 4031' => false },
      'Conforme a cláusula7 do contrato' => { 'Conforme a cláusula 7 do contrato' => true }
    }.each do |pagina, casos|
      casos.each do |trecho, confere|
        it "#{trecho.inspect} #{confere ? 'está' : 'não está'} em #{pagina.inspect}" do
          com_o_texto(pagina)
          responde([[trecho, 1]])

          expect(trechos).to eq(confere ? [trecho] : nil)
        end
      end
    end

    it 'o trecho de outra página, ou de página que não existe, não vale' do
      com_o_texto('Capa da apólice', aviso)
      [1, 9].each do |pagina|
        responde([['em até 7 dias corridos da data da ocorrência', pagina]])
        expect(procurar).to be_nil
      end
    end
  end

  describe 'a segunda procura' do
    it 'vem quando o trecho não confere, por dentro, e a resposta dela vale' do
      com_o_texto(aviso)
      responde([['em até 30 dias', 1]], [['em até 7 dias', 1]])

      expect(trechos).to eq(['em até 7 dias'])
      expect(cliente).to have_received(:create).twice
    end

    it 'também quando só um não confere, que pode ser a exclusão; na segunda, valem os que conferem' do
      com_o_texto(aviso)
      responde([['em até 7 dias', 1], ['não cobre granizo', 1]])

      expect(trechos).to eq(['em até 7 dias'])
      expect(cliente).to have_received(:create).twice
    end

    it 'e quando a IA falha; não deu nas duas, não há resposta, e o log não leva nada do texto nem da pergunta' do
      com_o_texto(aviso)
      linhas = []
      allow(Rails.logger).to receive(:warn) { |linha| linhas << linha.to_s }
      allow(cliente).to receive(:create).and_raise(Crm::Ai::ResponsesClient::Error, aviso)

      expect(procurar).to be_nil
      expect(cliente).to have_received(:create).twice
      expect(linhas.join).to include('[carteira][procura]')
      %w[sinistro batida].each { |parte| expect(linhas.join).not_to include(parte) }
    end
  end

  describe '"não aparece"' do
    it 'só com o PDF inteiro lido e enviado' do
      responde([])
      com_o_texto(aviso)
      expect(procurar.nada?).to be(true)

      com_o_texto(aviso, inteiro: false)
      expect(procurar).to have_attributes(trechos: [], nada?: false)

      stub_const("#{described_class}::CARACTERES", aviso.length + 5)
      com_o_texto(aviso, aviso)
      expect(procurar.nada?).to be(false)
    end

    it 'nunca pelo endosso, que só escreve o que mudou' do
      com_o_texto(aviso)
      responde([], endosso: true)

      expect(procurar.nada?).to be(false)
    end

    it 'do PDF longo demais, as páginas do segurado vão primeiro' do
      stub_const("#{described_class}::CARACTERES", 60)
      com_o_texto('x' * 50, 'Segurada: CPF 123.456.789-09')
      responde([])
      procurar

      expect(cliente).to(have_received(:create) { |**pedido| expect(JSON.parse(pedido[:input])['paginas'].pluck('numero')).to eq([2]) })
    end
  end

  # #4030: nunca o seguro de uma pessoa para outra.
  describe 'de quem é o texto' do
    let(:duas_pessoas) do
      ['Segurada CPF 123.456.789-09', 'Vidros: franquia R$ 420,00', 'Segurado CPF 529.982.247-25', 'Vidros: franquia R$ 999,00']
    end

    it 'do arquivo que a leitura não garantiu, a parte que tem o CPF de outra pessoa não responde' do
      com_o_texto(*duas_pessoas, guardado: lidas.except('so_dele'))
      responde([['Vidros: franquia R$ 999,00', 4]])
      expect(procurar).to be_nil

      responde([['Vidros: franquia R$ 420,00', 2]])
      expect(trechos).to eq(['Vidros: franquia R$ 420,00'])

      apolice.update!(dono_documento: nil)
      com_o_texto(*duas_pessoas, guardado: lidas.except('so_dele'))
      expect(procurar).to be_nil
    end

    it 'com a lista vazia, só responde se o número e o fim da vigência deste seguro estão no texto' do
      com_o_texto('Apólice EX-2026.001234 vale até 12/11/2027', aviso, guardado: { 'linhas' => [], 'pagamento' => {} })
      achado = [['em até 7 dias', 2]]
      responde(achado, numero: 'EX-2026.001234', fim_vigencia: '2027-11-12')
      expect(trechos).to eq(['em até 7 dias'])

      [{ numero: 'EX-9', fim_vigencia: '2027-11-12' }, { numero: 'EX-2026.001234', fim_vigencia: '2026-11-12' }, {}].each do |de_outro|
        responde(achado, **de_outro)
        expect(procurar).to be_nil
      end
    end

    it 'o PDF que espera a corretora e pode ser de outro não é nem perguntado' do
      com_o_texto(aviso, guardado: { 'linhas' => [], 'pagamento' => {}, 'diferente' => { 'caso' => 'outro' } })
      responde([['em até 7 dias', 1]])

      expect(procurar).to be_nil
      expect(cliente).not_to have_received(:create)
    end
  end

  it 'sem a IA da conta, não há resposta' do
    com_o_texto(aviso)
    allow(Autonomia::Prospecting::AiCredential).to receive(:new).and_return(instance_double(Autonomia::Prospecting::AiCredential, resolve: nil))

    expect(described_class.new(apolice).call('até quando aviso?')).to be_nil
  end
end
