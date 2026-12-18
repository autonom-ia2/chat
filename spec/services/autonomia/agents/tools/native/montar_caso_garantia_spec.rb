require 'rails_helper'

# #3991 (PR 3): o caso que o agente não cota vai pronto à equipe. As leituras dos PDFs já estão guardadas no anexo, como depois de
# `ler_edital_garantia`: nada é lido de novo nem pago. Os argumentos passam por JSON, como chegam do modelo. Tudo é fictício.
RSpec.describe Autonomia::Agents::Tools::Native::MontarCasoGarantia do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:conversa) { create(:conversation, account: account, assignee: nil) }
  let(:agente) { Autonomia::Agents::Agent.create!(account: account, name: 'Garantia', agent_type: 'custom') }
  let(:aditivo) do
    { 'tipo' => 'aditivo', 'numero_do_documento' => '2º Termo Aditivo 02/2026', 'contratada' => 'Construtora Exemplo Ltda',
      'documento_da_contratada' => '12.345.678/0001-95', 'quem_pede' => 'Município de Vale Sereno',
      'documento_de_quem_pede' => '11.222.333/0001-81', 'valor_do_documento' => 300_000, 'fim' => '2027-12-31',
      'outros_numeros' => [{ 'de' => 'contrato', 'numero' => 'Contrato 15/2025' }], 'garantias' => [] }
  end
  let(:contrato) do
    { 'tipo' => 'contrato', 'numero_do_documento' => 'Contrato 15/2025', 'inicio' => '2026-01-10', 'fim' => '2026-12-31',
      'cobertura_trabalhista' => true,
      'garantias' => [{ 'para' => 'assinar_o_contrato', 'exigida' => true, 'percentual' => 5, 'percentual_sobre' => 'valor_do_contrato',
                        'valor_da_garantia' => 12_500, 'entregar' => 'em até 10 dias da assinatura', 'arquivo' => 1, 'pagina' => 4,
                        'trecho' => 'A garantia será de 5% do valor do contrato.' }] }
  end

  let(:com_as_partes) do
    contrato.merge('contratada' => 'Construtora Exemplo Ltda', 'documento_da_contratada' => '12.345.678/0001-95',
                   'quem_pede' => 'Município de Vale Sereno', 'documento_de_quem_pede' => '11.222.333/0001-81')
  end

  def montar(**argumentos)
    turno = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil)
    JSON.parse(described_class.new(agent: agente, params: JSON.parse(argumentos.to_json), delivery: turno).call)
  end

  def cliente_manda(nome, lido: nil, tipo: 'application/pdf')
    mensagem = create(:message, account: account, inbox: conversa.inbox, conversation: conversa, message_type: :incoming)
    conteudo = tipo == 'application/pdf' ? '%PDF-1.4 teste' : 'texto de teste'
    arquivo = Rack::Test::UploadedFile.new(StringIO.new(conteudo), tipo, original_filename: nome)
    anexo = mensagem.attachments.create!(account: account, file_type: :file, file: arquivo)
    guardado = described_class::Caso::Edital::Guardado.cifrar(lido) if lido
    anexo.update!(meta: { Autonomia::Agents::Tools::Native::LerEditalGarantia::CHAVE => guardado }) if guardado
    anexo
  end

  def notas
    conversa.messages.where(private: true).pluck(:content)
  end

  describe 'o aditivo' do
    it 'pede um papel por vez, na ordem, e não deixa nota enquanto falta', :aggregate_failures do
      cliente_manda('aditivo.pdf', lido: aditivo)

      primeira = montar(caso: 'aditivo')
      cliente_manda('contrato.pdf', lido: contrato)
      segunda = montar(caso: 'aditivo')

      expect(primeira).to include('pronto' => false, 'falta' => 'contrato_original')
      expect(primeira['o_que_fazer']).to include('o contrato original, de antes do aditivo', 'nao_tem')
      expect(segunda).to include('pronto' => false, 'falta' => 'apolice_atual')
      expect(notas).to be_empty
    end

    it 'com o aditivo, o contrato e a apólice em foto, a equipe recebe o caso inteiro, uma vez só', :aggregate_failures do
      cliente_manda('aditivo.pdf', lido: aditivo)
      cliente_manda('contrato.pdf', lido: contrato)
      argumentos = { caso: 'aditivo', quem_fala: 'corretor', entregar_ate: '2026-12-22',
                     documentos_vistos: [{ tipo: 'apolice', descricao: 'apólice atual, número 077.000.123' }],
                     numeros: [{ de: 'apolice_anterior', numero: '077.000.123' }],
                     o_que_o_cliente_contou: 'O aditivo aumentou o valor e prorrogou até o fim de 2027.' }

      resposta = montar(**argumentos)
      de_novo = montar(**argumentos)

      expect(resposta['pronto']).to be(true)
      expect(resposta['o_que_fazer']).to include('Passe a conversa', 'Não prometa prazo')
      expect(resposta['o_que_fazer']).not_to include('Ainda falta')
      expect(de_novo['pronto']).to be(true)
      nota = notas.sole
      expect(nota).to include('Caso pronto para a equipe: aditivo de contrato que já tem garantia.',
                              'Quem fala: o corretor da empresa.',
                              'Empresa que precisa da garantia: Construtora Exemplo Ltda, 12.345.678/0001-95.',
                              'Quem pede a garantia: Município de Vale Sereno, 11.222.333/0001-81.',
                              'apólice anterior 077.000.123', 'aditivo 2º Termo Aditivo 02/2026', 'contrato Contrato 15/2025',
                              'R$ 300.000,00, valor do documento em aditivo.pdf',
                              'garantia do contrato: R$ 12.500,00 5% sobre valor do contrato (contrato.pdf, p. 4)',
                              'início 10/01/2026', 'fim do contrato 31/12/2027', 'entregar até 22/12/2026',
                              'Coberturas e exigências: ações trabalhistas.',
                              '- aditivo.pdf: aditivo', '- contrato.pdf: contrato',
                              '- apólice: apólice atual, número 077.000.123 (visto pelo agente)',
                              'Nada falta')
      expect(nota.scan('Contrato 15/2025').size).to eq(1)
    end

    # #3991 (PR 2): o Word que `ler_edital_garantia` leu conta como lido, e o agente não pede de novo o papel que o cliente mandou.
    it 'o aditivo em Word lido entra no caso como lido; o Word ainda não lido vai como não lido, não como arquivo que não abre',
       :aggregate_failures do
      word = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
      cliente_manda('aditivo.docx', lido: aditivo, tipo: word)
      cliente_manda('contrato-original.docx', tipo: word)

      resposta = montar(caso: 'aditivo', entregar_ate: '2026-12-22', nao_tem: %w[contrato_original apolice_atual])

      expect(resposta['pronto']).to be(true)
      expect(notas.sole).to include('aditivo 2º Termo Aditivo 02/2026', 'R$ 300.000,00, valor do documento em aditivo.docx',
                                    '- aditivo.docx: aditivo',
                                    '- contrato-original.docx: PDF ou Word que não deu para ler aqui; abra o arquivo nesta conversa')
    end

    it 'o que o cliente não tem vai à equipe como pendente, e o agente diz que ele manda depois', :aggregate_failures do
      cliente_manda('aditivo.pdf', lido: aditivo)

      resposta = montar(caso: 'aditivo', entregar_ate: '2026-12-22', nao_tem: %w[contrato_original apolice_atual])

      expect(resposta['pronto']).to be(true)
      expect(resposta['o_que_fazer']).to include('Ainda falta, com ele: o contrato original, de antes do aditivo; a última apólice')
      expect(notas.sole).to include('Ainda falta:', '- o contrato original: com o cliente, que disse não ter agora',
                                    '- a última apólice: com o cliente, que disse não ter agora')
    end
  end

  describe 'a Justiça, com documento que não abre' do
    it 'o PDF ilegível e o Word antigo vão listados para a equipe abrir, e o CPF de quem moveu a ação fica no documento', :aggregate_failures do
      cliente_manda('decisao-escaneada.pdf')
      cliente_manda('peticao.doc', tipo: 'application/msword')

      resposta = montar(caso: 'execucao_trabalhista', cnpj_da_empresa: '12.345.678/0001-95', quem_pede: 'Fulano de Tal',
                        cnpj_de_quem_pede: '123.456.789-09', valor: 45_000.5, base_do_valor: 'o valor da execução',
                        entregar_ate: '2026-12-30',
                        documentos_vistos: [{ tipo: 'decisao', descricao: 'o cliente disse que o PDF escaneado é a decisão' }])

      expect(resposta['pronto']).to be(true)
      nota = notas.sole
      expect(nota).to include('garantia na execução trabalhista', 'Quem pede a garantia: Fulano de Tal, CPF no documento.',
                              'R$ 45.000,50, dito pelo cliente (o valor da execução)',
                              '- decisao-escaneada.pdf: PDF ou Word que não deu para ler aqui; abra o arquivo nesta conversa',
                              '- peticao.doc: arquivo que o agente não abre (Word antigo .doc, planilha); abra nesta conversa')
      expect(nota).not_to include('123.456.789-09')
    end

    it 'sem a decisão, pede a decisão antes dos dados' do
      expect(montar(caso: 'judicial_civel')).to include('pronto' => false, 'falta' => 'decisao')
    end
  end

  describe 'as chamadas de um mesmo caso' do
    around do |exemplo|
      original = Rails.cache
      Rails.cache = ActiveSupport::Cache::MemoryStore.new
      exemplo.run
    ensure
      Rails.cache = original
    end

    it 'a apólice que o agente viu numa foto chega à nota, mesmo que a última chamada não a traga', :aggregate_failures do
      cliente_manda('aditivo.pdf', lido: aditivo)
      cliente_manda('contrato.pdf', lido: contrato)

      antes = montar(caso: 'aditivo', documentos_vistos: [{ tipo: 'apolice', descricao: 'apólice atual, número 077.000.123' }],
                     numeros: [{ de: 'apolice_anterior', numero: '077.000.123' }], nao_tem: %w[contrato_original])
      depois = montar(caso: 'aditivo', entregar_ate: '2026-12-22',
                      documentos_vistos: [{ tipo: 'apolice', descricao: 'apólice atual, número 077.000.123' }])

      expect(antes).to include('pronto' => false, 'falta' => 'entregar_ate')
      expect(depois['pronto']).to be(true)
      expect(notas.sole).to include('apólice anterior 077.000.123', '- apólice: apólice atual, número 077.000.123 (visto pelo agente)',
                                    'entregar até 22/12/2026')
      expect(notas.sole.scan('apólice atual, número 077.000.123').size).to eq(1)
    end

    # #3998: o valor novo vale, mas o antigo não some em silêncio: a equipe vê a troca.
    it 'o que ele não tem soma de uma chamada para a outra, e o valor novo vale, com o antigo como dito antes', :aggregate_failures do
      montar(caso: 'outra', cnpj_da_empresa: '12.345.678/0001-95', quem_pede: 'Órgão Antigo', nao_tem: %w[valor])
      montar(caso: 'outra', quem_pede: 'Município de Vale Sereno', nao_tem: %w[entregar_ate])

      expect(notas.sole).to include('Quem pede a garantia: Município de Vale Sereno, sem CNPJ (dito pelo cliente). Também citado como: ' \
                                    'Órgão Antigo (dito antes pelo cliente).',
                                    '- o valor da garantia: com o cliente, que disse não ter agora',
                                    '- até quando entregar a garantia: com o cliente, que disse não ter agora')
    end

    it 'o mesmo CNPJ escrito de outro jeito não é troca, e o que o modelo mandar como dito antes não conta', :aggregate_failures do
      montar(caso: 'outra', cnpj_da_empresa: '12.345.678/0001-95', quem_pede: 'Município de Vale Sereno', valor: 12_500)
      montar(caso: 'outra', cnpj_da_empresa: '12345678000195', valor: 12_500.0, entregar_ate: '2026-12-22',
             ditos_antes: { 'quem_pede' => ['Inventado'] })

      expect(notas.sole).to include('Empresa que precisa da garantia: sem nome, 12345678000195.', 'R$ 12.500,00, dito pelo cliente')
      expect(notas.sole).not_to include('dito antes', 'Inventado', 'divergem')
    end

    it 'a parte trocada vai com o CNPJ dela, e o número de outra coisa com os mesmos dígitos não some', :aggregate_failures do
      montar(caso: 'outra', cnpj_da_empresa: '12.345.678/0001-95', quem_pede: 'Órgão A', cnpj_de_quem_pede: '11.222.333/0001-81',
             numeros: [{ de: 'processo', numero: '45/2026' }])
      montar(caso: 'outra', quem_pede: 'Órgão B', cnpj_de_quem_pede: '98.765.432/0001-10', valor: 1000, entregar_ate: '2026-12-22',
             numeros: [{ de: 'contrato', numero: 'Contrato 45/2026' }])

      expect(notas.sole).to include('Quem pede a garantia: Órgão B, 98.765.432/0001-10 (dito pelo cliente). Confira, as fontes ' \
                                    'divergem: Órgão A, 11.222.333/0001-81 (dito antes pelo cliente).',
                                    'Números: processo 45/2026 · contrato Contrato 45/2026.')
      expect(notas.sole).not_to include('Também citado como', 'sem nome, 11.222.333')
    end

    it 'o pedido de uma pessoa vale só para a chamada em que veio' do
      montar(caso: 'outra', entregar_agora: true)

      expect(montar(caso: 'outra', quem_pede: 'Município de Vale Sereno')).to include('pronto' => false, 'falta' => 'cnpj_da_empresa')
    end
  end

  describe 'o resto' do
    it 'sem o cache, segue com o que veio na chamada' do
      montar(caso: 'outra', cnpj_da_empresa: '12.345.678/0001-95')

      expect(montar(caso: 'outra', quem_pede: 'Município de Vale Sereno')).to include('pronto' => false, 'falta' => 'cnpj_da_empresa')
    end

    it 'o nome errado em nao_tem volta ao modelo com os nomes certos, e nada é feito', :aggregate_failures do
      turno = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil)
      resposta = described_class.new(agent: agente, params: { 'caso' => 'aditivo', 'nao_tem' => %w[apolice_anterior] }, delivery: turno).call

      expect(resposta).to include('apolice_anterior não é um deles', 'apolice_atual', 'contrato_original')
      expect(notas).to be_empty
    end

    it 'o CNPJ que o cliente disse e o do documento não batem: a nota mostra os dois, com de onde veio cada um' do
      cliente_manda('contrato.pdf', lido: contrato.merge('documento_da_contratada' => '98.765.432/0001-10'))

      montar(caso: 'manutencao', cnpj_da_empresa: '12.345.678/0001-95', quem_pede: 'Empresa Contratante', entregar_ate: '2026-12-22')

      expect(notas.sole).to include('Empresa que precisa da garantia: sem nome, 12.345.678/0001-95 (dito pelo cliente). Confira, as ' \
                                    'fontes divergem: sem nome, 98.765.432/0001-10 (em contrato.pdf).')
    end

    # #3998: cada dado uma vez. O que o cliente disse e o documento traz igual vira uma linha só, com as duas origens.
    it 'o mesmo dado dito pelo cliente e lido em dois documentos sai uma vez; o prazo que diverge mostra os dois', :aggregate_failures do
      cliente_manda('contrato.pdf', lido: com_as_partes.merge('valor_do_documento' => 250_000))
      cliente_manda('aditivo.pdf', lido: aditivo.merge('valor_do_documento' => 250_000, 'garantias' => contrato['garantias']))

      montar(caso: 'aditivo', empresa: 'Construtora Exemplo', cnpj_da_empresa: '12345678000195', quem_pede: 'Município de Vale Sereno',
             valor: 12_500, inicio: '2026-02-01', entregar_ate: '2026-12-22', numeros: [{ de: 'outro', numero: '15/2025' }],
             coberturas_exigidas: ['Ações trabalhistas'], nao_tem: %w[apolice_atual])

      nota = notas.sole
      expect(nota).to include('Empresa que precisa da garantia: Construtora Exemplo, 12345678000195.',
                              'Quem pede a garantia: Município de Vale Sereno, 11.222.333/0001-81.',
                              'Números: contrato 15/2025 · aditivo 2º Termo Aditivo 02/2026.',
                              'R$ 250.000,00, valor do documento em aditivo.pdf, contrato.pdf',
                              'garantia do contrato: R$ 12.500,00 5% sobre valor do contrato ' \
                              '(aditivo.pdf, p. 4; contrato.pdf, p. 4; dito pelo cliente)',
                              'início 01/02/2026, dito pelo cliente (contrato.pdf traz 10/01/2026)',
                              'Coberturas e exigências: Ações trabalhistas.')
      expect(nota).not_to include('divergem', 'R$ 12.500,00, dito pelo cliente', 'Contrato 15/2025')
      expect(nota.scan('R$ 250.000,00').size).to eq(1)
    end

    # #3998: o que o cliente disse vale, mesmo sem CNPJ: a correção dele não cai para baixo, e o documento vai junto, para conferir.
    it 'o nome que o cliente disse sem CNPJ vale, com a parte que o documento traz para conferir' do
      cliente_manda('aditivo.pdf', lido: aditivo)

      montar(caso: 'aditivo', quem_pede: 'Prefeitura de Vale Sereno', entregar_ate: '2026-12-22', nao_tem: %w[contrato_original apolice_atual])

      expect(notas.sole).to include('Quem pede a garantia: Prefeitura de Vale Sereno, sem CNPJ (dito pelo cliente). Confira, as fontes ' \
                                    'divergem: Município de Vale Sereno, 11.222.333/0001-81 (em aditivo.pdf).')
    end

    # #3998: o nome do cliente sem CNPJ entra na parte que tem o mesmo nome, e o mesmo CNPJ escrito com outro nome é a mesma parte.
    it 'o mesmo CNPJ com dois nomes nos documentos e o nome do cliente sem CNPJ é uma parte só', :aggregate_failures do
      cliente_manda('contrato.pdf', lido: com_as_partes.merge('quem_pede' => 'Prefeitura Municipal de Vale Sereno'))
      cliente_manda('aditivo.pdf', lido: aditivo)

      montar(caso: 'aditivo', quem_pede: 'Município de Vale Sereno', entregar_ate: '2026-12-22', nao_tem: %w[apolice_atual])

      expect(notas.sole).to include('Quem pede a garantia: Município de Vale Sereno, 11.222.333/0001-81.')
      expect(notas.sole).not_to include('divergem', 'Também citado como')
    end

    # #3998: o contrato que começou há mais de dois meses vai à equipe com o caso montado, não só com a data.
    it 'o contrato em andamento pede o contrato e, com ele, vai à equipe com os papéis e os dados', :aggregate_failures do
      sem_contrato = montar(caso: 'contrato_em_andamento')
      cliente_manda('contrato.pdf', lido: com_as_partes)
      resposta = montar(caso: 'contrato_em_andamento', entregar_ate: '2026-12-22')

      expect(sem_contrato).to include('pronto' => false, 'falta' => 'contrato')
      expect(resposta['pronto']).to be(true)
      expect(notas.sole).to include('Caso pronto para a equipe: garantia de contrato que começou há mais de dois meses.',
                                    'Empresa que precisa da garantia: Construtora Exemplo Ltda, 12.345.678/0001-95.',
                                    'Quem pede a garantia: Município de Vale Sereno, 11.222.333/0001-81.', 'início 10/01/2026',
                                    'garantia do contrato: R$ 12.500,00', '- contrato.pdf: contrato', 'Nada falta')
    end

    it 'ele pede uma pessoa: o caso vai com o que tem, e o resto como ainda sem resposta', :aggregate_failures do
      resposta = montar(caso: 'adiantamento', entregar_agora: true)

      expect(resposta['pronto']).to be(true)
      expect(notas.sole).to include('Nenhum documento chegou.', '- o pedido de compra ou o contrato: com o cliente, ainda sem resposta',
                                    '- o CNPJ da empresa: com o cliente, ainda sem resposta')
    end

    it 'o prazo de entrega que o documento conta da assinatura não dispensa a data: o agente pergunta' do
      cliente_manda('contrato.pdf', lido: contrato.merge('documento_da_contratada' => '12.345.678/0001-95', 'quem_pede' => 'Empresa X'))

      expect(montar(caso: 'manutencao')).to include('pronto' => false, 'falta' => 'entregar_ate')
    end

    it 'com arquivos de outra garantia na conversa, só os deste caso entram', :aggregate_failures do
      cliente_manda('edital-antigo.pdf', lido: contrato.merge('tipo' => 'edital', 'quem_pede' => 'Órgão Antigo'))
      cliente_manda('aditivo.pdf', lido: aditivo)

      montar(caso: 'aditivo', arquivos_do_caso: ['aditivo.pdf'], nao_tem: %w[contrato_original apolice_atual], entregar_ate: '2026-12-22')

      expect(notas.sole).to include('- aditivo.pdf: aditivo')
      expect(notas.sole).not_to include('edital-antigo.pdf', 'Órgão Antigo')
    end

    it 'pelo caminho do turno, o que ele não tem chega no formato do esquema e vira pendente', :aggregate_failures do
      turno = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil)
      argumentos = described_class.openai_schema[:parameters][:properties].keys.index_with(nil)
                                  .merge('caso' => 'judicial_fiscal', 'nao_tem' => %w[decisao cnpj_da_empresa quem_pede valor entregar_ate])
      chamada = { 'name' => described_class.slug, 'arguments' => argumentos.to_json, 'call_id' => 'c1' }

      resposta = JSON.parse(Autonomia::Agents::Tools::Bound.new(agent: agente, native: described_class).execute(chamada, delivery: turno))

      expect(resposta).to include('pronto' => true)
      expect(notas.sole).to include('- a decisão que pede a garantia: com o cliente, que disse não ter agora')
    end

    it 'nome de arquivo que não bate com nenhum não apaga os documentos que chegaram' do
      cliente_manda('aditivo.pdf', lido: aditivo)

      expect(montar(caso: 'aditivo', arquivos_do_caso: ['aditivo-2.pdf'])).to include('falta' => 'contrato_original')
    end

    it 'o modelo consegue mandar o que ele não tem: a lista é de textos', :aggregate_failures do
      parametro = described_class.openai_schema[:parameters][:properties]['nao_tem']

      expect(parametro['items']).to eq('type' => 'string')
      expect(montar(caso: 'judicial_fiscal', nao_tem: %w[decisao])).to include('falta' => 'cnpj_da_empresa')
    end

    it 'um PDF que a leitura chamou de outro não vale como a decisão' do
      cliente_manda('procuracao.pdf', lido: { 'tipo' => 'outro', 'garantias' => [] })

      expect(montar(caso: 'judicial_civel')).to include('pronto' => false, 'falta' => 'decisao')
    end

    it 'a outra garantia não pede papel: só os dados, na ordem' do
      expect(montar(caso: 'outra', cnpj_da_empresa: '12.345.678/0001-95')).to include('pronto' => false, 'falta' => 'quem_pede')
    end

    it 'a nota não foi salva: o agente passa assim mesmo, sem prometer' do
      allow(Autonomia::Insurance::NotaNaHora).to receive(:postar).and_return(nil)

      resposta = montar(caso: 'outra', entregar_agora: true)

      expect(resposta).to include('pronto' => true, 'o_que_fazer' => described_class::TEXTO_SEM_NOTA)
    end
  end
end
