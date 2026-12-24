require 'rails_helper'

# #4184 — a régua das 20 perguntas: o cliente pergunta como quem escreve no WhatsApp, a consulta é a de verdade, o PDF é lido e conferido
# de verdade, e só a IA é dublada. Em cada pergunta com o PDF certo: o que o agente recebe traz a resposta, nada do que ele recebe manda
# passar para a equipe, e valor que não está no PDF não aparece. A pessoa, o carro e a apólice são inventados.
RSpec.describe Autonomia::Agents::Tools::Native::SegurosDoCliente, :aggregate_failures do
  include ActiveJob::TestHelper

  let(:account) do
    com_a_carteira!(conta_da_fase2).tap do |conta|
      conta.enable_features!(described_class::FLAG)
      Carteira::Leitor::Liberado.ligar!(conta)
    end
  end
  let!(:agent) { ligar_o_seguro_no!(criar_principal(account)) }
  let(:canal) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:marina) { create(:contact, account: account, name: 'Marina Teste da Silva', phone_number: '+5511900000031') }
  let(:conversa) do
    create(:conversation, account: account, inbox: canal.inbox, contact: marina,
                          contact_inbox: create(:contact_inbox, contact: marina, inbox: canal.inbox, source_id: '5511900000031'))
  end
  let(:apolice) do
    criar_apolice(marina, seguradora: 'Seguradora Exemplo', numero: '0531.26.0004030-1', bem: 'Modelo Exemplo 1.0 Flex 2024', placa: 'TST4E30',
                          dono_documento: '12345678909', inicio_vigencia: '2026-12-10', fim_vigencia: '2027-12-10')
  end
  let(:cliente) { instance_double(Crm::Ai::ResponsesClient) }
  # O que a IA dublada acha no texto, em cada procura: [trecho, página].
  let(:achados) { [] }

  # Não está no PDF: a IA inventou, e não pode chegar ao agente.
  let(:inventada) { ['Retrovisor', { franquia: 'R$ 999,00' }] }
  let(:coberturas_da_ia) do
    [['Colisão, incêndio e roubo', { limite: '100% da tabela FIPE', franquia: 'R$ 3.250,00' }],
     ['Danos materiais a terceiros', { limite: 'R$ 150.000,00' }], ['Danos corporais a terceiros', { limite: 'R$ 200.000,00' }],
     ['Para-brisa', { franquia: 'R$ 420,00' }], ['Vidro lateral', { franquia: 'R$ 180,00' }], ['Farol', { franquia: 'R$ 310,00' }],
     ['Guincho', { limite: 'até 400 km', telefone: '0800 000 4030' }], ['Carro reserva', { limite: '7 dias' }]]
  end

  before do
    travel_to(Time.zone.local(2026, 12, 24, 15))
    allow(Autonomia::Prospecting::AiCredential).to receive(:new)
      .and_return(instance_double(Autonomia::Prospecting::AiCredential, configured?: true, resolve: { api_key: 'teste' }))
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
    allow(cliente).to receive(:create) { |**pedido| { text: resposta_da_ia(pedido).to_json, usage: {} } }
  end

  def paginas
    ["SEGURADORA EXEMPLO S.A. Apólice de Seguro Auto nº 0531.26.0004030-1\nDocumento fictício, feito só para teste.\n" \
     "Vigência: das 24h de 10/12/2026 às 24h de 10/12/2027\nSegurada: Marina Teste da Silva CPF: 123.456.789-09\n" \
     "Veículo: Modelo Exemplo 1.0 Flex 2024 Placa: TST4E30\nPrêmio total: R$ 2.874,60\nPagamento: 6 parcelas de R$ 479,10",
     "Coberturas contratadas\nColisão, incêndio e roubo: 100% da tabela FIPE Franquia: R$ 3.250,00\n" \
     "Danos materiais a terceiros: R$ 150.000,00\nDanos corporais a terceiros: R$ 200.000,00\nPara-brisa: R$ 420,00\n" \
     "Vidro lateral: R$ 180,00\nFarol: R$ 310,00\nGuincho: até 400 km. Telefone: 0800 000 4030\nCarro reserva: 7 dias",
     "Cláusula 7. Alagamento e enchente\nA cobertura de colisão inclui a submersão do veículo em água doce\nproveniente de enchente.\n" \
     'Não estão cobertos os danos ao motor causados por tentativa de dar partida com o veículo submerso.',
     "Cláusula 11. Condutores\nCondutores com idade entre 18 e 25 anos estão cobertos\nsomente quando declarados na proposta.\n" \
     "Cláusula 15. Aviso de sinistro\nO sinistro deve ser comunicado em até 7 dias corridos da data da ocorrência."]
  end

  def guardar_a_apolice
    Tempfile.create(['apolice', '.pdf']) do |arquivo|
      Prawn::Document.generate(arquivo.path, page_size: 'A4') do |documento|
        documento.font_size 10
        paginas.each_with_index do |texto, indice|
          documento.start_new_page unless indice.zero?
          documento.text(texto)
        end
      end
      guardar_pdf_na(apolice, conteudo: File.binread(arquivo.path))
    end
  end

  # A leitura do PDF, como a rotina faz.
  def ler
    Carteira::Coberturas.pedir(apolice)
    Carteira::LerCoberturasJob.perform_now(apolice.id, apolice.coberturas_do_pdf)
    apolice.reload
  end

  def resposta_da_ia(pedido)
    dados = { numero: apolice.numero, fim_vigencia: '2027-12-10', endosso: false, outros_segurados: false }
    case pedido[:schema][:name]
    when Carteira::Coberturas::Perguntar::FEATURE then { **dados, coberturas: [*coberturas_da_ia, inventada].map { |uma| linha(*uma) } }
    when Carteira::Coberturas::Pagamento::FEATURE then { **dados, **parcelas }
    when Carteira::Coberturas::Procura::FEATURE then { **dados, trechos: achados.map { |um| { trecho: um.first, pagina: um.last, do_seguro: true } } }
    end
  end

  # A linha com o pedaço da página que vai do nome até o último valor dela.
  def linha(nome, valores)
    escrita = paginas[1].lines.find { |uma| uma.start_with?(nome) }.to_s.strip
    { nome: nome, contratada: true, limite: nil, franquia: nil, telefone: nil, socorro: valores.key?(:telefone), do_veiculo: false,
      trecho: escrita.presence || nome, pagina: 2, **valores }
  end

  def parcelas
    { parcelas: [], quantidade: 6, valor_de_cada_centavos: 47_910, trecho: '6 parcelas de R$ 479,10', pagina: 1, forma: nil, corretor_nome: nil,
      corretor_susep: nil, outros_segurados: false }
  end

  # O que o agente recebe da consulta, sem a orientação, que é a mesma para todos.
  def consultar(**params)
    entrega = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil, origin_message_id: 1)
    consulta = described_class.new(agent: agent, params: params.stringify_keys, delivery: entrega)
    JSON.parse(consulta.call).tap { @cartoes = entrega.cartoes }.except('orientacao')
  end

  # Todo número que o agente recebe do que foi lido está escrito no PDF.
  def valores_fora_do_pdf(resposta)
    do_seguro = resposta['seguros'].flat_map { |seguro| seguro.values_at('coberturas', 'pagamento', 'procura') }
    escritos = Carteira::Leitor::Tokens.new(paginas.join(' ')).blocos
    Carteira::Leitor::Tokens.new(do_seguro.to_json.tr('"', ' ')).blocos.select { |bloco| bloco.include?(',') && bloco.count('0-9') > 2 } - escritos
  end

  describe 'com o PDF certo guardado' do
    before do
      guardar_a_apolice
      ler
    end

    # A pergunta => [o que o agente consulta, o que precisa estar no que ele recebe].
    {
      '1. trincou meu vidro da frente, cobre?' => [{ cobertura: true }, ['Para-brisa | franquia: R$ 420,00']],
      '2. quebraram o farol do carro, quanto eu pago?' => [{ cobertura: true }, ['Farol | franquia: R$ 310,00']],
      '3. e o vidro da porta' => [{ cobertura: true }, ['Vidro lateral | franquia: R$ 180,00']],
      '5. carro parou na estrada, preciso de guincho' => [{}, ['telefone: 0800 000 4030']],
      '6. o guincho me leva até onde?' => [{ cobertura: true }, ['Guincho | limite: até 400 km']],
      '7. tenho direito a carro reserva? quantos dias' => [{ cobertura: true }, ['Carro reserva | limite: 7 dias']],
      '8. bati, quanto é minha franquia' => [{ cobertura: true }, ['franquia: R$ 3.250,00']],
      '9. bati no carro de outra pessoa, o seguro paga o dela?' => [{ cobertura: true }, ['Danos materiais a terceiros | limite: R$ 150.000,00']],
      '10. e se machucou alguém' => [{ cobertura: true }, ['Danos corporais a terceiros | limite: R$ 200.000,00']],
      '14. qto é minha parcela' => [{ parcela: true }, ['"quantas":6', '"valor_de_cada":"R$ 479,10"']],
      '17. [áudio] oi, cobre farol? / TST4E30' => [{ cobertura: true, placa: 'TST4E30' }, ['Farol | franquia: R$ 310,00']]
    }.each do |pergunta, (consulta, respostas)|
      it "#{pergunta}: o que o agente recebe já responde" do
        pagas = 0
        allow(cliente).to receive(:create) { pagas += 1 }
        recebido = consultar(**consulta)

        expect(recebido['situacao']).to eq('seguros')
        expect(recebido.to_json).to include(*respostas)
        expect(recebido.to_json).not_to include('equipe')
        expect(valores_fora_do_pdf(recebido)).to be_empty
        expect(pagas).to eq(0)
      end
    end

    # O que está escrito no texto, e a IA dublada acha.
    {
      '11. entrou água de enchente no motor, cobre?' =>
        ['Não estão cobertos os danos ao motor causados por tentativa de dar partida com o veículo submerso', 3],
      '12. meu filho de 19 pode dirigir?' =>
        ['Condutores com idade entre 18 e 25 anos estão cobertos somente quando declarados na proposta', 4],
      '13. quanto tempo tenho pra avisar da batida' => ['O sinistro deve ser comunicado em até 7 dias corridos da data da ocorrência', 4]
    }.each do |pergunta, (trecho, pagina)|
      it "#{pergunta}: a resposta vem do texto da apólice, no mesmo turno" do
        achados.push([trecho, pagina])
        recebido = consultar(procurar: pergunta)

        expect(recebido['situacao']).to eq('seguros')
        expect(recebido['seguros'].sole['procura']).to match([{ 'pagina' => pagina, 'de' => 'do seguro dele', 'diz' => include(trecho) }])
        expect(recebido.to_json).not_to include('equipe')
      end
    end

    it '4. arrancaram meu retrovisor: a peça que não está na lista não aparece na apólice, e o valor inventado pela IA não chega' do
      # A linha inventada deixa a lista incompleta: aí o caminho é procurar no texto.
      recebido = consultar(cobertura: true)
      expect(recebido['seguros'].sole['coberturas'].last).to include('`procurar`')
      expect(recebido.to_json).not_to include('Retrovisor')
      expect(recebido.to_json).not_to include('999')

      procurado = consultar(procurar: 'cobre retrovisor?')['seguros'].sole['procura']
      expect(procurado).to eq(Carteira::SegurosParaOAgente::Procura::NAO_APARECE)

      achados.push(['Retrovisor: franquia R$ 999,00', 2])
      expect(consultar(procurar: 'cobre retrovisor?').to_json).not_to include('999')
    end

    it '15. que dia vence a próxima: diz as parcelas, e a data que não está escrita não aparece na apólice' do
      expect(consultar(parcela: true)['seguros'].sole['pagamento']).to eq('quantas' => 6, 'valor_de_cada' => 'R$ 479,10')
      expect(consultar(procurar: 'data de vencimento da próxima parcela')['seguros'].sole['procura'])
        .to eq(Carteira::SegurosParaOAgente::Procura::NAO_APARECE)
    end

    it '16. me manda a apólice: o PDF sai junto da resposta' do
      expect(consultar(pdf: 'mandar')['pdf']).to include('vai agora')
      expect(@cartoes.sole).to include('tipo' => 'apolice_do_cliente') # rubocop:disable RSpec/InstanceVariable
    end

    it '20. o seguro do meu vizinho João cobre vidro?: nada do seguro dele aparece' do
      joao = create(:contact, account: account, name: 'João Vizinho')
      criar_apolice(joao, seguradora: 'Outra Exemplo', numero: 'VIZINHO-1', bem: 'Carro do Vizinho', dono_documento: '52998224725')

      expect(consultar(cobertura: true).to_json).not_to include('Vizinho', 'VIZINHO', 'Outra Exemplo')
    end
  end

  it 'a peça que não está na lista inteira é procurada no texto antes de o agente dizer que ela não aparece' do
    guardar_a_apolice
    allow(cliente).to receive(:create) do |**pedido|
      resposta = resposta_da_ia(pedido)
      resposta[:coberturas]&.pop
      { text: resposta.to_json, usage: {} }
    end
    ler
    recebido = consultar(cobertura: true)

    expect(recebido['seguros'].sole['coberturas'].size).to eq(coberturas_da_ia.size)
    expect(recebido.to_json).not_to include('procurar')
    expect(recebido.to_json).not_to include('equipe')
    orientacao = described_class::ORIENTACOES[:seguros]
    expect(orientacao.index('O que a lista não responde')).to be < orientacao.index('Só diga que não aparece')
    expect(orientacao).to include('quando `procura` disser isso', 'não chame a equipe')
    expect(described_class.description).to include('antes de dizer que não aparece nela')

    # Escrita só na regra dos vidros.
    allow(Carteira::TextoDoPdf).to receive(:de).and_wrap_original do |original, seguro|
      original.call(seguro).tap { |texto| texto.paginas[2].texto << ' A cobertura de vidros inclui os retrovisores externos.' }
    end
    allow(cliente).to receive(:create) { |**pedido| { text: resposta_da_ia(pedido).to_json, usage: {} } }
    achados.push(['A cobertura de vidros inclui os retrovisores externos', 3])
    expect(consultar(procurar: 'a cobertura de vidros inclui o retrovisor?')['seguros'].sole['procura'])
      .to match([hash_including('pagina' => 3, 'diz' => include('vidros inclui os retrovisores externos'))])
  end

  it '18. com o PDF de outra pessoa guardado, nada dele sai' do
    guardar_a_apolice
    apolice.update!(numero: 'EX-9', numero_chave: 'EX9', dono_documento: '52998224725')
    marina.update!(name: 'Outra Cliente Exemplo')
    campos = { 'numero' => '0531.26.0004030-1', 'segurado_nome' => 'Marina Teste da Silva', 'segurado_documento' => '12345678909',
               'fim_vigencia' => '2027-12-10' }
    lido = Carteira::Leitor::Resultado.lido(campos: campos, paginas_total: 4, paginas_enviadas: [1])
    allow(Carteira::Leitor::DoSeguro).to receive(:new).and_return(instance_double(Carteira::Leitor::DoSeguro, call: lido))
    ler
    achados.push(['Para-brisa: R$ 420,00', 2])

    [{ cobertura: true }, { procurar: 'cobre vidro?' }].each do |consulta|
      expect(consultar(**consulta).to_json).not_to include('420', 'Marina', '0004030', '2.874')
    end
    expect(Carteira::TextoDoPdf.tem?(apolice.reload)).to be(false)
  end

  it '19. sem o PDF, a equipe é quem guarda, e nada é inventado' do
    apolice
    expect(consultar(cobertura: true)['seguros'].sole['coberturas']).to eq(Carteira::SegurosParaOAgente::SEM_COBERTURAS)
  end
end
