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
  let(:frase) { '15.1. O sinistro deve ser comunicado assim que ocorrer, em até 7 dias corri- dos da data da ocorrência.' }
  let(:aviso) { "15.1. O sinistro deve ser comunicado\nassim que ocorrer, em até 7 dias corri-\ndos da data da ocorrência." }

  before { allow(Carteira::Coberturas).to receive(:confere?).and_return(true) }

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
      { text: { numero: nil, fim_vigencia: nil, outros_segurados: false, **dados, trechos: lista }.to_json, usage: {} }
    end
    allow(cliente).to receive(:create).and_return(*textos)
  end

  def procurar(pergunta = 'até quando aviso da batida?') = described_class.new(apolice, cliente: cliente).call(pergunta)

  def trechos = procurar&.trechos&.pluck('trecho')

  it 'manda a pergunta e as páginas, e devolve o trecho, a página e se é deste seguro' do
    com_o_texto('Capa da apólice', aviso)
    responde([['em até 7 dias corridos da data da ocorrência', 2], ['Capa da apólice', 1, false]])

    inteiro = '15.1. O sinistro deve ser comunicado assim que ocorrer, em até 7 dias corridos da data da ocorrência.'
    expect(procurar.trechos).to eq([{ 'trecho' => inteiro, 'pagina' => 2, 'do_seguro' => true },
                                    { 'trecho' => 'Capa da apólice', 'pagina' => 1, 'do_seguro' => false }])
    expect(cliente).to have_received(:create).once do |**pedido|
      entrada = JSON.parse(pedido[:input])
      expect(entrada).to include('pergunta' => 'até quando aviso da batida?', 'segurado_documento' => '12345678909')
      expect(entrada['paginas'].pluck('numero')).to eq([1, 2])
      expect(pedido).to include(schema: described_class::SCHEMA, timeout: be_within(5).of(described_class::TIMEOUT))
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

          expect(trechos).to(confere ? match([include(trecho)]) : be_nil)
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

  # O modelo copia do meio da frase, e a página diz o contrário.
  describe 'a frase inteira' do
    {
      'o "não" que ficou para trás volta' =>
        ['Cobre raio. Não estão cobertos os danos ao motor por tentativa de partida. Outra regra.',
         'estão cobertos os danos ao motor', 'Não estão cobertos os danos ao motor por tentativa de partida.'],
      'a exceção que vinha depois também' =>
        ["Alagamento: cobre enchente do\nveículo, exceto se o motorista tentar dar partida.", 'cobre enchente do veículo',
         'Alagamento: cobre enchente do veículo, exceto se o motorista tentar dar partida.'],
      'o título da lista, mesmo sem ponto' =>
        ["RISCOS EXCLUÍDOS\na) enchente;\nb) granizo;", 'granizo', 'RISCOS EXCLUÍDOS a) enchente; b) granizo;'],
      'o trecho que começa no meio da palavra volta inteiro' =>
        ['Item descoberto nesta apólice.', 'coberto nesta apólice', 'Item descoberto nesta apólice.'],
      'escrito em duas frases, vão as duas: a que nega pode ser a que responde' =>
        ['Cobre danos ao motor por colisão. Não cobre danos ao motor por enchente. Outra regra.', 'cobre danos ao motor',
         'cobre danos ao motor por colisão. Não cobre danos ao motor por enchente.'],
      'a mesma regra para mais e para menos são duas, mesmo que o modelo copie uma' =>
        ['Condutor ≤ 25 anos paga o dobro. Condutor > 25 anos paga metade.', 'Condutor ≤ 25 anos paga',
         'Condutor ≤ 25 anos paga o dobro. Condutor > 25 anos paga metade.'],
      'o sinal que o modelo trocou volta a ser o da página' =>
        ['Condutor ≤ 25 anos paga o dobro.', 'Condutor ≥ 25 anos paga', 'Condutor ≤ 25 anos paga o dobro.'],
      'a mesma frase escrita duas vezes vai uma vez só' =>
        ['Cobre vidro trincado. Outra regra. Cobre vidro trincado.', 'Cobre vidro trincado', 'Cobre vidro trincado.'],
      'a abreviação e o número da cláusula não terminam a frase' =>
        ['Conforme o art. 7. não cobre granizo.', 'cobre granizo', 'Conforme o art. 7. não cobre granizo.']
    }.each do |caso, (pagina, trecho, esperado)|
      it caso do
        com_o_texto(pagina)
        responde([[trecho, 1]])

        expect(trechos).to eq([esperado])
      end
    end

    it 'a exceção no fim de uma cláusula longa também volta' do
      clausula = "Cobre danos ao motor #{'por causas diversas ' * 25}exceto por tentativa de partida."
      com_o_texto("Outra regra. #{clausula} Mais uma regra.")
      responde([['Cobre danos ao motor', 1]])

      expect(trechos).to eq([clausula])
    end

    it 'três cláusulas grandes com o mesmo trecho vão juntas' do
      clausulas = %w[colisão enchente incêndio].map do |caso|
        "#{'Entre outras causas ' * 22}cobre danos ao motor por #{caso} #{'e outras causas ' * 30}descritas."
      end
      com_o_texto("Outra regra. #{clausulas.join(' ')}")
      responde([['cobre danos ao motor', 1]])

      expect(trechos).to eq([clausulas.join(' ')])
    end

    it 'repetido na mesma tabela, vai a tabela uma vez só' do
      tabela = %w[Para-brisa Lateral Farol Lanterna Retrovisor].map { |peca| "#{peca} Franquia R$ 350,00" }.join(' ')
      com_o_texto(tabela)
      responde([['Franquia R$ 350,00', 1]])

      expect(trechos).to eq([tabela])

      # As janelas de 300 caracteres terminam onde a seguinte começa.
      longe = Array.new(4) { |posicao| "Franquia R$ 350,00 #{"peca#{posicao} " * 100}" }.join
      com_o_texto(longe)
      responde([['Franquia R$ 350,00', 1]])
      expect(trechos).to eq([longe.delete_suffix('peca3 ' * 50).strip])
      expect(cliente).to have_received(:create).twice
    end

    it 'o que aparece em frases demais não responde' do
      com_o_texto((1..5).map { |numero| "Cobre vidro no caso #{numero} descrito." }.join(' '))
      responde([['Cobre vidro', 1]])

      expect(procurar).to be_nil
    end

    it 'sem ponto por perto, vai até a margem, em palavra inteira' do
      com_o_texto("#{'antes ' * 200}Vidros franquia#{' depois' * 200}")
      responde([['Vidros franquia', 1]])

      expect(trechos.sole.length).to be_between(500, 'Vidros franquia'.length + (2 * Carteira::Coberturas::Frase::MARGEM))
      expect(trechos.sole.split.uniq).to eq(%w[antes Vidros franquia depois])
    end
  end

  # #4204: "riscou o vidro" ia para a equipe, porque o modelo copiou o título da cláusula e pulou o item do meio.
  describe 'o título da cláusula com um item que não vem logo depois' do
    let(:clausula) do
      "Cláusula 9. Vidros e faróis\n9.1. A cobertura inclui os retrovisores externos.\n9.2. Não estão cobertos arranhões\ne manchas do vidro."
    end

    it 'vai a cláusula do título até o item, como está na página, sem outra procura' do
      com_o_texto("Índice\nCláusula 9. Vidros e faróis\nCláusula 10. Guincho", "Vigência de um ano.\n#{clausula}\nCláusula 10. Guincho")
      responde([["Cláusula 9. Vidros e faróis\n9.2. Não estão cobertos arranhões e manchas do vidro.", 2]])

      expect(procurar).to have_attributes(inteiro: true, faltou: false)
      expect(trechos.sole).to include(clausula.squish)
    end

    it 'o item escrito em dois lugares vai até o último, que pode ser a exclusão' do
      pagina = "Cláusula 9. Vidros\n9.1. Estão cobertos danos aos vidros por colisão.\n9.2. Não estão cobertos danos aos vidros por arranhões."
      com_o_texto(pagina)
      responde([["Cláusula 9. Vidros\nestão cobertos danos aos vidros", 1]])

      expect(trechos.sole).to include(pagina.squish)

      # Longe demais para ir tudo: vão a cláusula e a outra frase.
      com_o_texto("#{pagina}\n#{'Outra regra da apólice. ' * 70}Estão cobertos danos aos vidros por granizo.")
      expect(trechos.sole).to include('Cláusula 9. Vidros 9.1.', 'Não estão cobertos danos aos vidros por arranhões.', 'por granizo.')
    end

    it 'a emenda que não cabe na resposta não vale, e o outro trecho segue' do
      longa = ->(causa) { "Estão cobertos danos aos vidros por #{causa} #{'em via pública ou particular ' * 24}no país." }
      frases = %w[colisão granizo vandalismo].map(&longa).join("\n#{'Outra regra da apólice. ' * 60}\n")
      com_o_texto("Cláusula 9. Vidros #{'e faróis ' * 110}\n#{frases}\nGuincho até 400 km.")
      responde([["Cláusula 9. Vidros\nestão cobertos danos aos vidros", 1], ['Guincho até 400 km.', 1]])

      expect(trechos.sole).to include('Guincho até 400 km.')
    end

    it 'não vale com o item antes do título, com item que a página não tem, nem com os dois longe demais' do
      [["9.2. Não estão cobertos arranhões\nCláusula 9. Vidros e faróis", clausula],
       ["Cláusula 9. Vidros e faróis\n9.2. Estão cobertos arranhões", clausula],
       ["Cláusula 9. Vidros e faróis\n9.2. Não estão cobertos arranhões",
        "Cláusula 9. Vidros e faróis #{'texto da apólice ' * 90}9.2. Não estão cobertos arranhões"]].each do |copiado, pagina|
        com_o_texto(pagina)
        responde([[copiado, 1]])
        expect(trechos).to be_nil
      end
    end
  end

  describe 'a segunda procura' do
    it 'vem quando o trecho não confere, por dentro, e a resposta dela vale' do
      com_o_texto(aviso)
      responde([['em até 30 dias', 1]], [['em até 7 dias', 1]])

      expect(procurar).to have_attributes(trechos: [include('trecho' => frase)], faltou: false)
      expect(cliente).to have_received(:create).twice
    end

    it 'também quando só um não confere, que pode ser a exclusão; na segunda, valem os que conferem, e fica dito que um faltou' do
      com_o_texto(aviso)
      responde([['em até 7 dias', 1], ['não cobre granizo', 1]])

      expect(procurar).to have_attributes(trechos: [include('trecho' => frase)], faltou: true)
      expect(cliente).to have_received(:create).twice
    end

    # Negar o que a apólice cobre é o pior erro.
    it 'o que conferiu na primeira não se perde quando a segunda vem vazia ou falha' do
      com_o_texto(aviso)
      responde([['em até 7 dias', 1], ['não cobre granizo', 1]], [])
      expect(procurar).to have_attributes(trechos: [include('trecho' => frase)], faltou: true, nada?: false)

      lista = [['em até 7 dias', 1], ['não cobre granizo', 1]].map { |trecho, pagina| { trecho: trecho, pagina: pagina, do_seguro: true } }
      primeira = { text: { numero: nil, fim_vigencia: nil, outros_segurados: false, trechos: lista }.to_json, usage: {} }
      idas = [-> { primeira }, -> { raise Crm::Ai::ResponsesClient::Error, 'fora do ar' }]
      allow(cliente).to receive(:create) { idas.shift.call }
      expect(procurar).to have_attributes(trechos: [include('trecho' => frase)], faltou: true, nada?: false)
    end

    # Repetida, ela tomaria o lugar dos outros trechos, e o agente passaria à equipe o que já tem.
    it 'a mesma frase, copiada com outro hífen em cada uma, vai uma vez só' do
      com_o_texto(aviso)
      responde([['em até 7 dias corridos da data', 1], ['não cobre granizo', 1]], [['em até 7 dias corri- dos da data', 1]])

      expect(procurar).to have_attributes(trechos: [include('trecho' => frase)], faltou: false)
    end

    it 'a primeira trouxe algo que não confere e a segunda nada: não se diz que não aparece' do
      com_o_texto(aviso)
      responde([['não cobre granizo', 1]], [])

      expect(procurar).to have_attributes(trechos: [], nada?: false)
    end

    it 'a primeira não viu que o arquivo tem a apólice de mais alguém, e a segunda viu: a página do outro não responde' do
      com_o_texto("CPF 123.456.789-09\nCapa", "CPF 529.982.247-25\n#{aviso}", guardado: lidas.merge('so_dele' => nil, 'conferido' => {}))
      textos = [[false, [['em até 7 dias', 2], ['não cobre granizo', 2]]], [true, []]].map do |outros, trazidos|
        lista = trazidos.map { |trecho, pagina| { trecho: trecho, pagina: pagina, do_seguro: true } }
        { text: { numero: nil, fim_vigencia: nil, outros_segurados: outros, trechos: lista }.to_json, usage: {} }
      end
      allow(cliente).to receive(:create).and_return(*textos)

      expect(procurar).to have_attributes(trechos: [], nada?: false)
    end

    it 'a segunda falhou, e só uma leitura disse que o arquivo é de uma pessoa só: vale a página do segurado, e não a do outro CPF' do
      vidros = ['Segurada CPF 123.456.789-09', 'Vidros: franquia R$ 420,00', 'Segurado CPF 529.982.247-25', 'Vidros: franquia R$ 999,00']
      com_o_texto(*vidros, guardado: lidas.except('so_dele').merge('conferido' => { 'usar' => 'anexar' }))
      { ['Vidros: franquia R$ 420,00', 2] => ['Vidros: franquia R$ 420,00'], ['Vidros: franquia R$ 999,00', 4] => nil }.each do |achado, esperado|
        lista = [achado, ['não cobre granizo', 1]].map { |trecho, pagina| { trecho: trecho, pagina: pagina, do_seguro: true } }
        primeira = { text: { numero: nil, fim_vigencia: nil, outros_segurados: false, trechos: lista }.to_json, usage: {} }
        idas = [-> { primeira }, -> { raise Crm::Ai::ResponsesClient::Error, 'fora do ar' }]
        allow(cliente).to receive(:create) { idas.shift.call }

        expect(trechos).to eq(esperado)
      end
    end

    # O cliente está esperando: a segunda só tem o que sobrou da primeira.
    it 'cabe no tempo que resta; quando ele acabou, valem os que conferem na primeira' do
      com_o_texto(aviso)
      agora = 100.0
      gasta = 20
      prazos = []
      allow(Process).to receive(:clock_gettime).and_call_original
      allow(Process).to receive(:clock_gettime).with(Process::CLOCK_MONOTONIC) { agora }
      lista = [['em até 7 dias', 1], ['não cobre granizo', 1]].map { |trecho, pagina| { trecho: trecho, pagina: pagina, do_seguro: true } }
      allow(cliente).to receive(:create) do |**pedido|
        prazos << pedido[:timeout]
        agora += gasta
        { text: { numero: nil, fim_vigencia: nil, outros_segurados: false, trechos: lista }.to_json, usage: {} }
      end

      expect(procurar).to have_attributes(faltou: true)
      expect(prazos).to eq([described_class::TIMEOUT, described_class::TIMEOUT - gasta])

      gasta = described_class::TIMEOUT - 1
      expect(procurar).to have_attributes(trechos: [include('trecho' => frase)], faltou: true)
      expect(prazos.size).to eq(3)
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

    it 'do arquivo com a apólice de mais alguém, a parte que tem o CPF de outra pessoa não responde, nem com o PDF conferido' do
      [lidas.except('so_dele'), lidas.except('so_dele').merge('conferido' => { 'usar' => 'anexar' })].each do |guardado|
        com_o_texto(*duas_pessoas, guardado: guardado)
        responde([['Vidros: franquia R$ 999,00', 4]], outros_segurados: true)
        expect(procurar).to be_nil

        responde([['Vidros: franquia R$ 420,00', 2]], outros_segurados: true)
        expect(trechos).to eq(['Vidros: franquia R$ 420,00'])
      end

      apolice.update!(dono_documento: nil)
      com_o_texto(*duas_pessoas, guardado: lidas.except('so_dele'))
      expect(procurar).to be_nil
    end

    it 'a página em que uma apólice acaba e a outra começa não responde, nem as seguintes sem CPF' do
      com_o_texto('Segurada CPF 123.456.789-09', 'CPF 123.456.789-09 vidros R$ 420,00 Segurado Outro CPF 529.982.247-25 vidros R$ 999,00',
                  'Farol: franquia R$ 111,00', guardado: lidas.except('so_dele'))
      [['vidros R$ 420,00', 2], ['Farol: franquia R$ 111,00', 3]].each do |trecho|
        responde([trecho], outros_segurados: true)
        expect(procurar).to be_nil
      end
    end

    it 'a página que não coube na pergunta também diz de quem é a anterior' do
      stub_const("#{described_class}::CARACTERES", 100)
      com_o_texto('Vidros: franquia R$ 999,00', "Segurado CPF 529.982.247-25 #{'x' * 90}", 'Segurada CPF 123.456.789-09',
                  guardado: lidas.except('so_dele'))
      responde([['Vidros: franquia R$ 999,00', 1]], outros_segurados: true)

      expect(procurar).to be_nil
    end

    it 'a primeira página, sem CPF, é de quem aparece na seguinte' do
      { 'Segurado CPF 529.982.247-25' => nil, 'Segurada CPF 123.456.789-09' => ['Vidros: franquia R$ 420,00'] }.each do |segunda, esperado|
        com_o_texto('Vidros: franquia R$ 420,00', segunda, *duas_pessoas, guardado: lidas.except('so_dele'))
        responde([['Vidros: franquia R$ 420,00', 1]], outros_segurados: true)
        expect(trechos).to eq(esperado)
      end
    end

    # A IA erra: diz que só há uma pessoa. O que a corretora conferiu é que o PDF é deste seguro, e não que não traz mais ninguém.
    it 'com a apólice de duas pessoas e a IA dizendo que só há uma, nada da outra responde, nem com o PDF conferido' do
      paginas = ['Apólice EX-2026.001234 Segurada CPF 123.456.789-09', 'Vidros: franquia R$ 420,00',
                 'Apólice EX-2026.009999 Segurado CPF 529.982.247-25 Farol: franquia R$ 888,00', 'Vidros: franquia R$ 999,00']
      da_outra = [['Farol: franquia R$ 888,00', 3], ['Vidros: franquia R$ 999,00', 4]]
      [{}, { 'conferido' => { 'usar' => 'anexar' } }, { 'conferido' => { 'usar' => 'certo', 'outro_documento' => true } }].each do |marca|
        com_o_texto(*paginas, guardado: lidas.except('so_dele').merge(marca))
        da_outra.each do |trecho|
          responde([trecho])
          expect(procurar).to be_nil
        end

        responde([['Vidros: franquia R$ 420,00', 2]])
        expect(trechos).to eq(['Vidros: franquia R$ 420,00'])
      end
    end

    it 'no PDF conferido de uma pessoa só, respondem a página com o CPF dela, a sem CPF nenhum e a do arquivo com outro documento' do
      { 'Segurada CPF 123.456.789-09 Farol: R$ 310,00' => {}, 'Segurada CPF 529.982.247-25 Farol: R$ 310,00' => { 'outro_documento' => true },
        'Capa Farol: R$ 310,00' => {} }.each do |capa, marca|
        com_o_texto(capa, 'Vidros: franquia R$ 420,00', guardado: lidas.except('so_dele').merge('conferido' => { 'usar' => 'certo', **marca }))
        responde([['Farol: R$ 310,00', 1], ['Vidros: franquia R$ 420,00', 2]])
        expect(trechos).to match([include('Farol: R$ 310,00'), 'Vidros: franquia R$ 420,00'])
      end
    end

    it 'o CPF do condutor, na página com o número desta apólice, não cala as seguintes; a página só dele não responde' do
      paginas = ['Apólice EX-2026.001234 Segurada CPF 123.456.789-09', 'Apólice EX-2026.001234 Condutor CPF 529.982.247-25 com desconto',
                 'Vidros: franquia R$ 420,00']
      [{}, { 'conferido' => { 'usar' => 'anexar' } }, { 'conferido' => { 'usar' => 'certo', 'outro_documento' => true } }].each do |marca|
        com_o_texto(*paginas, guardado: lidas.except('so_dele').merge(marca))
        responde([['Vidros: franquia R$ 420,00', 3]])
        expect(trechos).to eq(['Vidros: franquia R$ 420,00'])

        responde([['com desconto', 2]])
        expect(procurar).to be_nil
      end
    end

    it 'o número escrito no PDF com outra pontuação é o mesmo' do
      apolice.update!(numero: 'EX2026001234')
      com_o_texto('Apólice EX-2026.001234 Segurada CPF 123.456.789-09', 'Apólice EX-2026.001234 Condutor CPF 529.982.247-25',
                  'Vidros: franquia R$ 420,00', guardado: lidas.except('so_dele'))
      responde([['Vidros: franquia R$ 420,00', 3]])

      expect(trechos).to eq(['Vidros: franquia R$ 420,00'])
    end

    it 'no PDF do casal, a apólice em que ele é só o condutor não responde' do
      paginas = ['Apólice EX-2026.001234 Segurada CPF 123.456.789-09', 'Vidros: franquia R$ 420,00',
                 'Apólice EX-2026.009999 Segurado CPF 529.982.247-25 Condutora CPF 123.456.789-09 Farol: franquia R$ 888,00',
                 'Vidros: franquia R$ 999,00']
      com_o_texto(*paginas, guardado: lidas.except('so_dele').merge('conferido' => { 'usar' => 'anexar' }))
      { ['Vidros: franquia R$ 420,00', 2] => ['Vidros: franquia R$ 420,00'], ['Farol: franquia R$ 888,00', 3] => nil,
        ['Vidros: franquia R$ 999,00', 4] => nil }.each do |trecho, esperado|
        responde([trecho])
        expect(trechos).to eq(esperado)
      end
    end

    it 'o PDF conferido com outro documento e o CPF do condutor na capa responde' do
      capa = 'Apólice EX-2026.001234 Segurada CPF 529.982.247-25 Condutor CPF 123.456.789-09 Farol: R$ 310,00'
      com_o_texto(capa, 'Vidros: franquia R$ 420,00',
                  guardado: lidas.except('so_dele').merge('conferido' => { 'usar' => 'certo', 'outro_documento' => true }))
      responde([['Farol: R$ 310,00', 1], ['Vidros: franquia R$ 420,00', 2]])

      expect(trechos).to match([include('Farol: R$ 310,00'), 'Vidros: franquia R$ 420,00'])

      # E a apólice do condutor, no mesmo arquivo, não.
      com_o_texto(capa, 'Apólice EX-2026.009999 Segurado CPF 123.456.789-09', 'Vidros: franquia R$ 999,00',
                  guardado: lidas.except('so_dele').merge('conferido' => { 'usar' => 'certo', 'outro_documento' => true }))
      responde([['Vidros: franquia R$ 999,00', 3]])
      expect(procurar).to be_nil
    end

    it 'com a lista vazia, só responde se o número e o fim da vigência deste seguro estão no texto' do
      com_o_texto('Apólice EX-2026.001234 vale até 12/11/2027', aviso, guardado: { 'linhas' => [], 'pagamento' => {} })
      achado = [['em até 7 dias', 2]]
      responde(achado, numero: 'EX-2026.001234', fim_vigencia: '2027-11-12')
      expect(trechos).to eq([frase])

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
