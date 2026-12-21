require 'rails_helper'

# #3967 — ler o edital inteiro. O PDF é de verdade (Prawn e `pdftotext`); o modelo e o PNCP são de mentira, e tudo é fictício.
RSpec.describe Autonomia::Agents::Tools::Native::LerEditalGarantia do
  include AkadGarantia

  let(:account) { create(:account, locale: 'pt_BR') }
  # Um canal de cliente (a API): o widget do site recusa o Word com o tipo genérico (#3991).
  let(:conversa) { create(:conversation, account: account, assignee: nil, inbox: create(:channel_api, account: account).inbox) }
  let(:agente) { Autonomia::Agents::Agent.create!(account: account, name: 'Garantia', agent_type: 'custom') }
  let(:modelo) { instance_double(Crm::Ai::ResponsesClient) }
  let(:frase) { 'A garantia de proposta será de 1% do valor estimado da contratação, com validade de 90 dias.' }
  let(:capa) { 'Pregão Eletrônico 012/2026 do Município de Vale Sereno. Objeto: reforma da escola municipal, com material e mão de obra. ' * 3 }
  let(:item) do
    { 'para' => 'participar_da_licitacao', 'exigida' => true, 'percentual' => 1, 'percentual_sobre' => 'valor_estimado', 'valor' => nil,
      'validade' => '90 dias', 'aceita_seguro' => true, 'arquivo' => 1, 'pagina' => 1, 'trecho' => frase }
  end
  let(:lido) do
    { 'tipo' => 'edital', 'quem_pede' => 'Município de Vale Sereno', 'documento_de_quem_pede' => '11.222.333/0001-81',
      'numero_do_documento' => 'Pregão 012/2026', 'valor_do_documento' => 240_000.55, 'garantias' => [item], 'lotes' => [] }
  end

  around { |exemplo| no_ambiente_da_akad { exemplo.run } }

  before do
    limpar_redis_do_leitor
    resolver_hosts_das_prontas
    allow(Crm::Ai::CredentialResolver).to receive(:new)
      .and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'k', source: :hook }))
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(modelo)
    modelo_le(lido)
  end

  def modelo_le(*respostas)
    allow(modelo).to receive(:create).and_return(*respostas.map { |resposta| { text: resposta.to_json } })
  end

  def ler(**argumentos)
    turno = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil)
    saida = described_class.new(agent: agente, params: argumentos.transform_keys(&:to_s), delivery: turno).call
    saida.start_with?('{') ? JSON.parse(saida) : saida
  end

  def pdf(*paginas)
    Prawn::Fonts::AFM.hide_m17n_warning = true
    Prawn::Document.new.tap do |documento|
      paginas.each_with_index do |texto, indice|
        documento.start_new_page if indice.positive?
        next documento.image(texto.to_s, width: 500) if texto.is_a?(Pathname)

        texto.present? ? documento.text(texto) : documento.stroke_horizontal_rule
      end
    end.render
  end

  def cliente_manda(conteudo, nome: 'edital.pdf', tipo: 'application/pdf')
    mensagem = create(:message, account: account, inbox: conversa.inbox, conversation: conversa, message_type: :incoming)
    arquivo = Rack::Test::UploadedFile.new(StringIO.new(conteudo), tipo, original_filename: nome)
    mensagem.attachments.create!(account: account, file_type: :file, file: arquivo)
  end

  # Um .docx de verdade: o zip com o word/document.xml, um parágrafo por texto.
  def word(*paragrafos)
    corpo = paragrafos.map { |texto| "<w:p><w:r><w:t>#{texto}</w:t></w:r></w:p>" }.join
    xml = '<?xml version="1.0" encoding="UTF-8"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">' \
          "<w:body>#{corpo}</w:body></w:document>"
    Zip::OutputStream.write_buffer do |saida|
      saida.put_next_entry('word/document.xml')
      saida.write(xml)
    end.string
  end

  describe 'o Word que o cliente mandou (#3991)' do
    let(:docx) { 'application/vnd.openxmlformats-officedocument.wordprocessingml.document' }

    it 'lê inteiro e confere a frase, sem dizer uma página que o Word não tem', :aggregate_failures do
      anexo = cliente_manda(word(capa, frase), nome: 'edital.docx', tipo: docx)

      lido_do_word = ler

      expect(lido_do_word['garantias'].sole).to include('conferido' => true, 'arquivo' => 'edital.docx', 'valor_da_garantia' => 2400.01)
      expect(lido_do_word['garantias'].sole).not_to have_key('pagina')
      expect(lido_do_word).to include('arquivo_lido' => 'edital.docx')
      expect(anexo.reload.meta[described_class::CHAVE]).to be_a(String)
      expect(modelo).to have_received(:create).once do |pedido|
        expect(pedido[:input].sole[:content].sole[:text]).to include('[[arquivo 1, página 1]]', frase)
      end
    end

    it 'o Word que chega como "arquivo qualquer" também é lido' do
      cliente_manda(word(capa, frase), nome: 'contrato.docx', tipo: 'application/octet-stream')

      expect(ler).to include('arquivo_lido' => 'contrato.docx')
    end

    it 'o Word quebrado ou sem texto pede só as páginas, sem gastar leitura', :aggregate_failures do
      cliente_manda('isto não é um Word', nome: 'edital.docx', tipo: docx)
      expect(ler).to include(described_class::TEXTO_ILEGIVEL)

      cliente_manda(word(''), nome: 'scan.docx', tipo: docx)
      expect(ler).to include(described_class::TEXTO_ILEGIVEL)
      expect(modelo).not_to have_received(:create)
    end

    it 'o Word antigo (.doc) não é escolhido: a ferramenta diz que não há documento' do
      cliente_manda("\xD0\xCF\x11\xE0".b, nome: 'edital.doc', tipo: 'application/msword')

      expect(ler).to include(described_class::TEXTO_NAO_VEIO)
    end
  end

  describe 'o PDF que o cliente mandou' do
    it 'acha a frase na página certa, faz a conta do percentual e não paga duas vezes', :aggregate_failures do
      anexo = cliente_manda(pdf(capa, frase))

      primeira = ler
      segunda = ler

      expect(primeira['garantias'].sole).to include('pagina' => 2, 'conferido' => true, 'arquivo' => 'edital.pdf', 'valor_da_garantia' => 2400.01)
      expect(primeira).to include('documento_de_quem_pede' => AkadGarantia::ORGAO, 'arquivo_lido' => 'edital.pdf')
      expect(primeira).not_to include('observacao', 'outros_arquivos')
      expect(segunda).to eq(primeira)
      expect(anexo.reload.meta[described_class::CHAVE]).to be_a(String)
      expect(anexo.meta.to_json).not_to include(AkadGarantia::ORGAO, 'Vale Sereno')
      expect(modelo).to have_received(:create).once do |pedido|
        expect(pedido[:schema]).to eq(described_class::Edital::Formato::SCHEMA)
        expect(pedido[:input].sole[:content].sole[:text]).to include('[[arquivo 1, página 2]]', frase)
      end
    end

    it 'a frase que não está no documento sai sem conferir, e o agente confirma com o cliente', :aggregate_failures do
      modelo_le(lido.merge('garantias' => [item.merge('trecho' => 'A garantia será de 5% do valor do contrato, em dinheiro.')]))
      cliente_manda(pdf(capa, frase))

      resposta = ler

      expect(resposta['garantias'].sole).to include('conferido' => false)
      expect(resposta['observacao']).to eq(described_class::Edital::Conferencia::A_CONFIRMAR)
    end

    it 'nenhuma garantia exigida: diz isso, em vez de inventar' do
      modelo_le(lido.merge('garantias' => []))
      cliente_manda(pdf(capa))

      expect(ler).to include('garantias' => [], 'observacao' => described_class::Edital::Conferencia::SEM_GARANTIA)
    end

    # #4021: a CDA não pede garantia; quem pede é a empresa, para tirar a penhora. Os dados do processo vão com os nomes da cotação.
    it 'a peça de processo sem exigência de garantia não vira "não pede garantia", e os dados do processo chegam', :aggregate_failures do
      processo = { 'tipo' => 'certidao_de_divida_ativa', 'quem_pede' => 'União', 'numero_do_documento' => '5001234-56.2026.4.03.6100',
                   'cda' => '80.2.26.000123-45', 'tributo' => 'IPI', 'acao' => 'execucao_fiscal', 'tribunal' => '1ª Vara de Execuções Fiscais',
                   'acrescimo' => 30, 'garantias' => [], 'lotes' => [] }
      modelo_le(processo)
      cliente_manda(pdf("Certidão de Dívida Ativa 80.2.26.000123-45. #{capa}"), nome: 'cda.pdf')

      resposta = ler

      expect(resposta).not_to have_key('observacao')
      expect(resposta).to include('cda' => '80.2.26.000123-45', 'tributo' => 'IPI', 'acao' => 'execucao_fiscal', 'acrescimo' => 30)
    end

    it 'em lotes, a conta vai em cada lote, arredondada para cima', :aggregate_failures do
      modelo_le(lido.merge('lotes' => [{ 'nome' => 'Lote 1', 'valor' => 333.33 }, { 'nome' => 'Lote 2', 'valor' => nil }]))
      cliente_manda(pdf(capa, frase))

      resposta = ler

      expect(resposta['lotes']).to eq([{ 'nome' => 'Lote 1', 'valor' => 333.33, 'valor_da_garantia' => 3.34 }, { 'nome' => 'Lote 2' }])
      expect(resposta['garantias'].sole).not_to have_key('valor_da_garantia')
    end

    it 'o número da resposta não está na frase citada: sai sem conferir', :aggregate_failures do
      modelo_le(lido.merge('garantias' => [item.merge('percentual' => 10)]))
      cliente_manda(pdf(capa, frase))
      expect(ler['garantias'].sole).to include('conferido' => false)

      virgula = 'A garantia de proposta será de 1,0% do valor estimado da contratação.'
      modelo_le(lido.merge('garantias' => [item.merge('percentual' => 10, 'trecho' => virgula.sub('1,0', '10'))]))
      cliente_manda(pdf(capa, virgula))
      expect(ler['garantias'].sole).to include('conferido' => false)
    end

    it 'o número cortado no meio, ou que é de outra coisa na frase, não confere', :aggregate_failures do
      { [1, 'A garantia de proposta será de 1'] => 'A garantia de proposta será de 10% do valor estimado.',
        [5, '5% do valor estimado da contratação'] => 'A garantia de proposta será de 0,5% do valor estimado da contratação.',
        [5, 'A garantia de proposta será de 0, 5% do valor estimado.'] => 'A garantia de proposta será de 0,5% do valor estimado.',
        [1.5, 'Conforme a cláusula 1, 5% do valor serão exigidos.'] => 'Conforme a cláusula 1, 5% do valor serão exigidos.',
        [5, 'A garantia de proposta será de 1 5% do valor estimado.'] => 'A garantia de proposta será de 15% do valor estimado.',
        [10, 'A garantia será de 5% em até 10 dias.'] => 'A garantia será de 5% em até 10 dias.' }.each do |(percentual, trecho), pagina|
        modelo_le(lido.merge('garantias' => [item.merge('percentual' => percentual, 'trecho' => trecho)]))
        cliente_manda(pdf(capa, pagina))
        expect(ler['garantias'].sole).to include('conferido' => false)
      end
    end

    it 'a garantia em reais confere com o valor escrito em reais', :aggregate_failures do
      escrito = 'O licitante prestará garantia de R$ 12.500,00 (doze mil e quinhentos reais), com validade de 90 dias.'
      { 12_500 => true, 90 => false }.each do |valor, conferido|
        modelo_le(lido.merge('garantias' => [item.merge('percentual' => nil, 'valor' => valor, 'trecho' => escrito)]))
        cliente_manda(pdf(capa, escrito))
        expect(ler['garantias'].sole).to include('conferido' => conferido)
      end
    end

    it 'o "1,00" que é por cento não confere como um real' do
      escrito = 'A garantia será de 1,00 (um por cento) do valor estimado.'
      modelo_le(lido.merge('garantias' => [item.merge('percentual' => nil, 'valor' => 1, 'trecho' => escrito)]))
      cliente_manda(pdf(capa, escrito))

      expect(ler['garantias'].sole).to include('conferido' => false)
    end

    it 'a garantia que entra na conta dos lotes vem primeiro, para o cliente confirmar a que não confere', :aggregate_failures do
      garantias = Array.new(6) { |indice| item.merge('para' => 'assinar_o_contrato', 'pagina' => indice + 1) } + [item.merge('percentual' => 5)]
      modelo_le(lido.merge('garantias' => garantias, 'lotes' => [{ 'nome' => 'Lote 1', 'valor' => 100 }]))
      cliente_manda(pdf(capa, frase))

      resposta = ler

      expect(resposta['garantias'].first).to include('percentual' => 5, 'conferido' => false)
      expect(resposta['garantias'].size).to eq(6)
      expect(resposta['observacao']).to include(described_class::Edital::Conferencia::A_CONFIRMAR)
    end

    it 'a retificação que dispensa a garantia aparece, mesmo com seis exigências antes, e o agente pergunta qual vale', :aggregate_failures do
      dispensa = item.merge('exigida' => false, 'percentual' => nil, 'percentual_sobre' => nil, 'trecho' => 'Fica dispensada a garantia de proposta.')
      garantias = Array.new(6) { |indice| item.merge('pagina' => indice + 1) } + [dispensa]
      modelo_le(lido.merge('garantias' => garantias, 'lotes' => [{ 'nome' => 'Lote 1', 'valor' => 100 }]))
      cliente_manda(pdf(capa, frase))

      resposta = ler

      conferencia = described_class::Edital::Conferencia
      expect(resposta['garantias'].first).to include('exigida' => false)
      expect(resposta['observacao']).to include(format(conferencia::DIVERGE, campos: conferencia::SE_EXIGE))
    end

    it 'a que não aceita seguro aparece, mesmo depois da sexta e com outra garantia dispensada', :aggregate_failures do
      garantias = Array.new(6) { |indice| item.merge('pagina' => indice + 1) } +
                  [item.merge('aceita_seguro' => false), item.merge('para' => 'assinar_o_contrato', 'exigida' => false)]
      modelo_le(lido.merge('garantias' => garantias))
      cliente_manda(pdf(capa, frase))

      resposta = ler

      expect(resposta['garantias'].first).to include('aceita_seguro' => false)
      expect(resposta['observacao']).to eq(format(described_class::Edital::Conferencia::SEM_SEGURO, garantias: 'a garantia da licitação'))
    end

    it 'lotes com percentuais diferentes, mesmo depois da sexta garantia: sem conta' do
      garantias = Array.new(7) { |indice| item.merge('pagina' => indice + 1, 'percentual' => indice == 6 ? 5 : 1) }
      modelo_le(lido.merge('garantias' => garantias, 'lotes' => [{ 'nome' => 'Lote 1', 'valor' => 100 }]))
      cliente_manda(pdf(capa, frase))

      expect(ler['lotes']).to eq([{ 'nome' => 'Lote 1', 'valor' => 100 }])
    end

    it 'partes do documento que discordam, e lotes demais: avisa antes da cotação', :aggregate_failures do
      stub_const("#{described_class::Edital::Leitura}::PARTE", 100)
      lotes = Array.new(12) { |indice| { 'nome' => "Lote #{indice + 1}", 'valor' => 100 } }
      modelo_le(lido, lido.merge('valor_do_documento' => 500_000, 'lotes' => lotes))
      cliente_manda(pdf(frase + capa, capa))

      resposta = ler

      conferencia = described_class::Edital::Conferencia
      divergencia = 'o valor do edital ou do contrato (R$ 240.000,55 ou R$ 500.000,00)'
      expect(resposta['observacao']).to include(format(conferencia::DIVERGE, campos: divergencia),
                                                format(conferencia::MAIS_LOTES, total: 12))
      expect(resposta['lotes'].size).to eq(10)
      expect(resposta.keys.first).to eq('observacao')
    end

    it 'lê o mais novo e conta dos outros; com o nome, lê o que foi pedido', :aggregate_failures do
      cliente_manda(pdf(capa, frase), nome: 'contrato.pdf')
      cliente_manda(pdf(capa, frase), nome: 'edital.pdf')

      expect(ler).to include('arquivo_lido' => 'edital.pdf', 'outros_arquivos' => ['contrato.pdf'])
      expect(ler(nome_do_arquivo: 'Contrato.pdf')).to include('arquivo_lido' => 'contrato.pdf', 'outros_arquivos' => ['edital.pdf'])
    end

    it 'escaneado: o PDF vai ao modelo, que lê a imagem, e nada sai conferido', :aggregate_failures do
      cliente_manda(pdf(nil))

      expect(ler['garantias'].sole).to include('conferido' => false, 'pagina' => 1)
      expect(modelo).to have_received(:create) do |pedido|
        expect(pedido[:input].sole[:content].last).to include(type: 'input_file', file_data: start_with('data:application/pdf;base64,'))
      end
    end

    it 'escaneado em parte: o PDF vai inteiro como imagem; comprido demais, segue com o texto e avisa que faltou', :aggregate_failures do
      cliente_manda(pdf(capa, nil))
      ler
      expect(modelo).to have_received(:create) { |pedido| expect(pedido[:input].sole[:content].last).to include(type: 'input_file') }

      modelo_le(lido.merge('garantias' => []))
      cliente_manda(pdf(capa, *[nil] * 61))
      expect(ler).to include('garantias' => [], 'observacao' => described_class::Edital::Conferencia::INCOMPLETA)
    end

    it 'uma página escaneada no meio de um edital em texto também é lida' do
      cliente_manda(pdf(*[capa * 3] * 15, Rails.root.join('spec/assets/sample.png')))
      ler

      expect(modelo).to have_received(:create) { |pedido| expect(pedido[:input].sole[:content].last).to include(type: 'input_file') }
    end

    it 'o arquivo que o cliente apagou não é lido', :aggregate_failures do
      cliente_manda(pdf(capa, frase)).message.update!(content_attributes: { 'deleted_by_contact_at' => '2026-12-16T12:00:00Z' })

      expect(ler).to include(described_class::TEXTO_NAO_VEIO)
      expect(modelo).not_to have_received(:create)
    end

    it 'escaneado comprido: pede só as páginas da garantia, sem gastar leitura', :aggregate_failures do
      cliente_manda(pdf(*[nil] * 61))

      expect(ler).to include(described_class::TEXTO_ILEGIVEL)
      expect(modelo).not_to have_received(:create)
    end

    it 'a segunda parte falha: fica com a primeira, avisa que faltou e não guarda no anexo', :aggregate_failures do
      stub_const("#{described_class::Edital::Leitura}::PARTE", 100)
      anexo = cliente_manda(pdf(frase + capa, capa))
      fila = [-> { { text: lido.to_json } }, -> { raise Crm::Ai::ResponsesClient::Error.new('lento', status: 503) }]
      allow(modelo).to receive(:create) { fila.shift.call }

      primeira = ler

      expect(primeira['garantias'].sole).to include('conferido' => true)
      expect(primeira['observacao']).to eq(described_class::Edital::Conferencia::INCOMPLETA)
      expect(ler).to eq(primeira)
      expect(anexo.reload.meta.to_h).not_to have_key(described_class::CHAVE)
    end

    it 'sem PDF na conversa, pede o arquivo; o que não é PDF, pede só as páginas', :aggregate_failures do
      expect(ler).to include(described_class::TEXTO_NAO_VEIO)

      cliente_manda('isto não é um PDF')
      expect(ler).to include(described_class::TEXTO_ILEGIVEL)
      expect(modelo).not_to have_received(:create)
    end

    it 'sem chave de IA, ou com o provedor fora, segue sem falar de erro e não guarda nada', :aggregate_failures do
      anexo = cliente_manda(pdf(capa, frase))
      allow(modelo).to receive(:create).and_raise(Crm::Ai::ResponsesClient::Error.new('lento', status: 503))
      expect(ler).to include(described_class::TEXTO_INDISPONIVEL)

      allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(instance_double(Crm::Ai::CredentialResolver, resolve: nil))
      expect(ler).to include(described_class::TEXTO_INDISPONIVEL)
      expect(anexo.reload.meta.to_h).not_to have_key(described_class::CHAVE)
    end

    it 'a chave da instalação não paga a leitura, e o agente com a leitura de arquivos desligada não lê', :aggregate_failures do
      cliente_manda(pdf(capa, frase))
      allow(Crm::Ai::CredentialResolver).to receive(:new)
        .and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'k', source: :system }))
      expect(ler).to include(described_class::TEXTO_INDISPONIVEL)

      allow(Autonomia::Agents::Config).to receive(:operate_media_enabled?).and_return(false)
      expect(ler).to include(described_class::TEXTO_INDISPONIVEL)
      expect(modelo).not_to have_received(:create)
    end
  end

  # #3984: o papel que mais chega é o contrato, e quem faz a conta da data final é o servidor.
  describe 'o contrato, o ofício e o aditivo' do
    let(:vigencia) { 'O prazo de vigência do contrato é de 12 (doze) meses, contados da data da assinatura.' }
    let(:datas) { 'Vale Sereno, 31 de janeiro de 2026. Vigência de 01/02/2026 a 31.12.2026.' }
    let(:exigencia) { 'A CONTRATADA prestará garantia de 5% do valor do contrato, com validade de 90 dias após o término da vigência.' }
    let(:do_contrato) do
      item.merge('para' => 'assinar_o_contrato', 'percentual' => 5, 'percentual_sobre' => 'valor_do_contrato', 'trecho' => exigencia,
                 'prazo' => { 'quantidade' => 90, 'unidade' => 'dias', 'conta_de' => 'fim_do_contrato', 'trecho' => exigencia })
    end
    let(:contrato) do
      lido.merge('tipo' => 'contrato', 'contratada' => 'Construtora Exemplo Ltda', 'documento_da_contratada' => '12.345.678/0001-95',
                 'data_do_documento' => '2026-01-31', 'garantias' => [do_contrato],
                 'prazo_do_contrato' => { 'quantidade' => 12, 'unidade' => 'meses', 'conta_de' => 'assinatura', 'so_execucao' => false,
                                          'trecho' => vigencia })
    end

    # As datas dos contratos de teste são de janeiro de 2026: lidos em fevereiro, eles ainda não começaram há meses (#3991).
    before { travel_to Time.zone.local(2026, 2, 10, 12) }

    def ler_o_contrato(papel = contrato, *paginas, **argumentos)
      modelo_le(papel)
      cliente_manda(pdf(capa + datas, vigencia, exigencia, *paginas), nome: 'contrato.pdf')
      ler(**argumentos)
    end

    it 'soma o tempo depois do contrato, mostra a conta e separa as duas empresas', :aggregate_failures do
      resposta = ler_o_contrato

      expect(resposta['garantias'].sole).to include('garantia_ate' => '2027-05-01', 'conferido' => true, 'valor_da_garantia' => 12_000.03,
                                                    'conta_do_prazo' => 'fim do contrato em 31/01/2027 + 90 dias = garantia até 01/05/2027')
      expect(resposta).to include('documento_de_quem_pede' => AkadGarantia::ORGAO, 'documento_da_contratada' => AkadGarantia::EMPRESA)
      expect(resposta).not_to have_key('observacao')
    end

    it 'sem a data da assinatura, pede só ela; com ela, refaz a conta sem ler de novo', :aggregate_failures do
      faltando = ler_o_contrato(contrato.merge('data_do_documento' => nil))
      expect(faltando['garantias'].sole).to include('falta_para_a_data_final' => described_class::Edital::Prazo::FALTA_O_INICIO)

      expect(ler(inicio_do_contrato: '2026-03-10')['garantias'].sole).to include('garantia_ate' => '2027-06-08')
      expect(ler(fim_do_contrato: '2027-12-31')['garantias'].sole).to include('garantia_ate' => '2028-03-30')
      expect(modelo).to have_received(:create).once
    end

    it 'a data que não está escrita no contrato é confirmada com o cliente, e a resposta dele tira o aviso', :aggregate_failures do
      resposta = ler_o_contrato(contrato.merge('fim' => '2026-11-30'))

      expect(resposta['observacao']).to eq(format(described_class::Edital::Conferencia::DATA_A_CONFIRMAR, data: 'o fim do contrato (2026-11-30)'))
      expect(resposta).not_to have_key('a_confirmar')
      expect(ler(fim_do_contrato: '2026-12-31')).not_to have_key('observacao')
    end

    # #3991: contrato assinado há meses é com a equipe, e o agente diz isso logo.
    it 'o contrato que começou há mais de dois meses avisa na frente; o início certo, dito pelo cliente, tira o aviso', :aggregate_failures do
      travel_to Time.zone.local(2026, 12, 16, 12)
      aviso = format(described_class::Edital::Prazo::JA_COMECOU, inicio: '31/01/2026', inicio_iso: '2026-01-31')

      expect(ler_o_contrato['observacao']).to eq(aviso)
      expect(ler(inicio_do_contrato: '2026-12-20')).not_to have_key('observacao')
      %w[edital aditivo].each { |tipo| expect(ler_o_contrato(contrato.merge('tipo' => tipo))['observacao'].to_s).not_to include(aviso) }
    end

    it 'o documento que só aceita fiança ou caução: diz isso na frente e não pede para confirmar o valor', :aggregate_failures do
      fianca = do_contrato.merge('aceita_seguro' => false, 'trecho' => 'A garantia será prestada somente por fiança bancária.')
      resposta = ler_o_contrato(contrato.merge('garantias' => [fianca]))

      expect(resposta['observacao']).to eq(format(described_class::Edital::Conferencia::SEM_SEGURO, garantias: 'a garantia do contrato'))
      expect(resposta['garantias'].sole).to include('aceita_seguro' => false, 'conferido' => false)
    end

    it 'o aditivo sem a data final pergunta até quando o contrato vale, em vez de somar ao início antigo' do
      expect(ler_o_contrato(contrato.merge('tipo' => 'aditivo'), inicio_do_contrato: '2025-01-31')['garantias'].sole)
        .to include('falta_para_a_data_final' => described_class::Edital::Prazo::FALTA_O_FIM)
    end

    it 'o mês sem o dia de partida vai para o dia seguinte' do
      expect(ler_o_contrato(contrato.merge('garantias' => [do_contrato.merge('prazo' => nil, 'validade' => nil)]),
                            inicio_do_contrato: '2027-02-28')['garantias'].sole).to include('garantia_ate' => '2028-02-28')
      expect(ler(inicio_do_contrato: '2028-02-29')['garantias'].sole).to include('garantia_ate' => '2029-03-01')
    end

    it 'prazo que não é número: usa a data escrita, ou pergunta, e nunca o fim do contrato em silêncio', :aggregate_failures do
      escrita = do_contrato.merge('prazo' => nil, 'validade' => 'até 31 de março de 2027', 'valida_ate' => '2027-03-31')
      expect(ler_o_contrato(contrato.merge('garantias' => [escrita]), 'Garantia válida até 31 de março de 2027.')['garantias'].sole)
        .to include('garantia_ate' => '2027-03-31', 'conferido' => true)

      solta = do_contrato.merge('prazo' => nil, 'validade' => 'até o recebimento definitivo')
      expect(ler_o_contrato(contrato.merge('garantias' => [solta]))['garantias'].sole)
        .to include('falta_para_a_data_final' => described_class::Edital::Prazo::FALTA_A_DATA)
    end

    it 'o quadro-resumo leva o prazo da cláusula; dois prazos diferentes, o cliente decide', :aggregate_failures do
      quadro = do_contrato.merge('prazo' => nil, 'validade' => nil)
      resposta = ler_o_contrato(contrato.merge('garantias' => [quadro, do_contrato]))
      expect(resposta['garantias'].pluck('garantia_ate').uniq).to eq(['2027-05-01'])

      outro = do_contrato.merge('prazo' => do_contrato['prazo'].merge('quantidade' => 5))
      conferencia = described_class::Edital::Conferencia
      expect(ler_o_contrato(contrato.merge('garantias' => [outro, do_contrato]))['observacao'])
        .to include(format(conferencia::DIVERGE, campos: conferencia::PRAZO_DA_GARANTIA))
    end

    it 'em partes: a vigência vale mais que a execução, e prazos diferentes vão para o cliente', :aggregate_failures do
      stub_const("#{described_class::Edital::Leitura}::PARTE", 100)
      execucao = contrato['prazo_do_contrato'].merge('quantidade' => 8, 'so_execucao' => true)
      modelo_le(contrato.merge('prazo_do_contrato' => execucao), contrato)
      cliente_manda(pdf(capa + datas, vigencia + exigencia))
      expect(ler['garantias'].sole).to include('garantia_ate' => '2027-05-01')

      conferencia = described_class::Edital::Conferencia
      modelo_le(contrato, contrato.merge('prazo_do_contrato' => contrato['prazo_do_contrato'].merge('quantidade' => 18)))
      cliente_manda(pdf(capa + datas, vigencia + exigencia))
      expect(ler['observacao']).to include(format(conferencia::DIVERGE, campos: conferencia::PRAZO_DO_CONTRATO))
    end

    it 'a ordem de serviço não é a assinatura: pergunta a data', :aggregate_failures do
      ordem = contrato['prazo_do_contrato'].merge('conta_de' => 'ordem_de_servico')

      expect(ler_o_contrato(contrato.merge('prazo_do_contrato' => ordem))['garantias'].sole).not_to have_key('garantia_ate')
    end

    it 'o prazo só da execução não vira o fim do contrato: avisa e pergunta', :aggregate_failures do
      resposta = ler_o_contrato(contrato.merge('prazo_do_contrato' => contrato['prazo_do_contrato'].merge('so_execucao' => true)))

      expect(resposta['garantias'].sole).to include('falta_para_a_data_final' => described_class::Edital::Prazo::FALTA_O_FIM)
      expect(resposta['observacao']).to eq(described_class::Edital::Conferencia::SO_EXECUCAO)
    end

    it 'o prazo que não está na frase sai sem conferir', :aggregate_failures do
      errado = do_contrato.merge('prazo' => do_contrato['prazo'].merge('quantidade' => 60))
      resposta = ler_o_contrato(contrato.merge('garantias' => [errado]))

      expect(resposta['garantias'].sole).to include('conferido' => false)
      expect(resposta['observacao']).to eq(described_class::Edital::Conferencia::A_CONFIRMAR)
    end

    it 'sem tempo a mais, vai até o fim do contrato; dia útil e adiantamento sem prazo ficam sem conta', :aggregate_failures do
      uteis = do_contrato['prazo'].merge('unidade' => 'dias_uteis')
      garantias = [{ 'prazo' => nil, 'validade' => 'a do contrato', 'acompanha_o_contrato' => true }, { 'prazo' => uteis },
                   { 'para' => 'adiantamento', 'prazo' => nil }].map { |troca| do_contrato.merge(troca) }
      datas = ler_o_contrato(contrato.merge('inicio' => '2026-02-01', 'fim' => '2026-12-31', 'garantias' => garantias))['garantias']

      expect(datas.pluck('garantia_ate')).to eq(['2026-12-31', nil, nil])
      expect(datas.first['conta_do_prazo']).to eq('fim do contrato em 31/12/2026, sem tempo a mais')
      expect(datas.second['falta_para_a_data_final']).to eq(described_class::Edital::Prazo::FALTA_A_DATA)
      expect(datas.third).not_to have_key('falta_para_a_data_final')
    end

    it 'o percentual sobre o valor anual usa a base escrita; a que não está no documento não confere', :aggregate_failures do
      anual = do_contrato.merge('percentual_sobre' => 'valor_anual', 'valor_da_base' => 80_000)
      expect(ler_o_contrato(contrato.merge('garantias' => [anual]), 'O valor anual do contrato é de R$ 80.000,00.')['garantias'].sole)
        .to include('valor_da_garantia' => 4000.0, 'conferido' => true)

      inventada = anual.merge('valor_da_base' => 90_000)
      expect(ler_o_contrato(contrato.merge('garantias' => [inventada]))['garantias'].sole).to include('conferido' => false)
    end

    it 'o ofício e o aditivo contam sobre o contrato; a exigência fora do comum vem com a página', :aggregate_failures do
      clausula = 'O pagamento da garantia será feito à primeira demanda do CONTRATANTE, sem discussão.'
      atencao = [{ 'o_que' => 'primeira_demanda', 'arquivo' => 1, 'pagina' => 1, 'trecho' => clausula }]
      %w[oficio aditivo].each do |tipo|
        resposta = ler_o_contrato(contrato.merge('tipo' => tipo, 'atencao' => atencao), clausula)

        expect(resposta['garantias'].sole).to include('valor_da_garantia' => 12_000.03)
        expect(resposta['atencao'].sole).to include('o_que' => 'primeira_demanda', 'pagina' => 4, 'conferido' => true)
      end
    end

    it 'a garantia que acabaria antes do contrato não sai como certa' do
      curta = do_contrato.merge('prazo' => do_contrato['prazo'].merge('quantidade' => 90, 'conta_de' => 'inicio_do_contrato'))

      expect(ler_o_contrato(contrato.merge('garantias' => [curta]))['garantias'].sole)
        .to include('falta_para_a_data_final' => format(described_class::Edital::Prazo::ANTES_DO_FIM, ate: '01/05/2026', fim: '31/01/2027'))
    end

    it 'a conta sobre um prazo de contrato que não está no texto sai sem conferir', :aggregate_failures do
      trocado = contrato['prazo_do_contrato'].merge('quantidade' => 24)

      expect(ler_o_contrato(contrato.merge('prazo_do_contrato' => trocado))['garantias'].sole).to include('conferido' => false)
      expect(ler(fim_do_contrato: '2027-01-31')['garantias'].sole).to include('garantia_ate' => '2027-05-01', 'conferido' => true)
    end

    it 'em partes: a cobertura de multas que só o anexo pede não some, e vem na frente', :aggregate_failures do
      stub_const("#{described_class::Edital::Leitura}::PARTE", 100)
      modelo_le(contrato.merge('cobertura_de_multas' => false), contrato.merge('cobertura_de_multas' => true))
      cliente_manda(pdf(capa + datas, vigencia + exigencia))

      expect(ler).to include('cobertura_de_multas' => true)
      expect(ler.keys.first).to eq('cobertura_de_multas')
    end

    it 'dois contratantes: o primeiro é quem pede, e o outro vem com o CNPJ conferido', :aggregate_failures do
      outros = [{ 'nome' => 'Agro Modelo S.A.', 'documento' => '12.345.678/0001-95' }, { 'nome' => 'Filial', 'documento' => '00.000.000/0000-00' }]
      resposta = ler_o_contrato(contrato.merge('outros_contratantes' => outros))

      expect(resposta['documento_de_quem_pede']).to eq(AkadGarantia::ORGAO)
      expect(resposta['outros_contratantes']).to eq([{ 'nome' => 'Agro Modelo S.A.', 'documento' => AkadGarantia::EMPRESA }, { 'nome' => 'Filial' }])
    end

    it '"1 200 dias" é um número só: nem o trecho cortado nem a frase inteira conferem 200', :aggregate_failures do
      frase = 'A vigência será de 1 200 dias contados da assinatura do contrato.'
      prazo = { 'quantidade' => 200, 'unidade' => 'dias', 'conta_de' => 'assinatura', 'so_execucao' => false,
                'trecho' => '200 dias contados da assinatura do contrato' }

      expect(ler_o_contrato(contrato.merge('prazo_do_contrato' => prazo), frase)['prazo_do_contrato']).to include('conferido' => false)
      expect(ler_o_contrato(contrato.merge('prazo_do_contrato' => prazo.merge('trecho' => frase)), frase)['prazo_do_contrato'])
        .to include('conferido' => false)
    end

    it 'o fim lido antes do início não some na soma do tempo a mais' do
      resposta = ler_o_contrato(contrato.merge('inicio' => '2026-02-01', 'fim' => '2026-01-31'))

      expect(resposta['garantias'].sole)
        .to include('falta_para_a_data_final' => format(described_class::Edital::Prazo::FIM_ANTES_DO_INICIO, fim: '31/01/2026', inicio: '01/02/2026'))
    end

    it 'o início que o cliente disse não apaga o aviso do fim que não está no texto, se a conta ainda usa esse fim', :aggregate_failures do
      ler_o_contrato(contrato.merge('fim' => '2026-11-30', 'prazo_do_contrato' => nil))
      aviso = format(described_class::Edital::AvisosDoPrazo::DATA_A_CONFIRMAR, data: 'o fim do contrato (2026-11-30)')

      expect(ler(inicio_do_contrato: '2026-02-01')['observacao']).to include(aviso)
      expect(ler(fim_do_contrato: '2026-12-31')).not_to have_key('observacao')
    end

    it 'a data do documento fora do texto: na conta da assinatura, o início responde; fora dela, vai direto para a cotação', :aggregate_failures do
      na_conta = format(described_class::Edital::AvisosDoPrazo::DATA_A_CONFIRMAR, data: 'a data do documento (2026-03-15)')
      fora = format(described_class::Edital::AvisosDoPrazo::DATA_DA_COTACAO, data: '2026-03-15')
      da_ordem = contrato['prazo_do_contrato'].merge('conta_de' => 'ordem_de_servico')

      expect(ler_o_contrato(contrato.merge('data_do_documento' => '2026-03-15'))['observacao']).to include(na_conta)
      expect(ler(inicio_do_contrato: '2026-03-15')['observacao'].to_s).not_to include(na_conta)
      resposta = ler_o_contrato(contrato.merge('data_do_documento' => '2026-03-15', 'prazo_do_contrato' => da_ordem))
      expect(resposta['observacao']).to include(fora)
      expect(resposta['observacao']).not_to include(na_conta)
    end

    it 'a data do documento confirmada para a cotação não volta como aviso na chamada seguinte da leitura', :aggregate_failures do
      fora = format(described_class::Edital::AvisosDoPrazo::DATA_DA_COTACAO, data: '2026-03-15')
      da_ordem = contrato['prazo_do_contrato'].merge('conta_de' => 'ordem_de_servico')
      ler_o_contrato(contrato.merge('data_do_documento' => '2026-03-15', 'prazo_do_contrato' => da_ordem))

      expect(ler(fim_do_contrato: '2027-03-15')['observacao'].to_s).to include(fora)
      expect(ler(fim_do_contrato: '2027-03-15', data_do_documento: '2026-03-16')['observacao'].to_s).not_to include(fora)
    end

    it 'em partes que discordam do prazo do contrato: a conta usa o mais longo, e o cliente fica sabendo', :aggregate_failures do
      stub_const("#{described_class::Edital::Leitura}::PARTE", 100)
      longo = contrato['prazo_do_contrato'].merge('quantidade' => 18)
      modelo_le(contrato, contrato.merge('prazo_do_contrato' => longo))
      cliente_manda(pdf(capa + datas, vigencia + exigencia))

      expect(ler['prazo_do_contrato']).to include('quantidade' => 18)
      expect(ler['prazos_do_contrato'].pluck('quantidade')).to contain_exactly(12, 18)
      expect(ler['observacao']).to include(described_class::Edital::AvisosDoPrazo::PRAZO_DO_CONTRATO)
    end

    it 'três meses e 91 dias: vale o que acaba mais tarde pelo calendário, não pela média' do
      stub_const("#{described_class::Edital::Leitura}::PARTE", 100)
      meses = contrato['prazo_do_contrato'].merge('quantidade' => 3)
      modelo_le(contrato.merge('data_do_documento' => '2027-03-01', 'prazo_do_contrato' => meses),
                contrato.merge('data_do_documento' => '2027-03-01', 'prazo_do_contrato' => meses.merge('quantidade' => 91, 'unidade' => 'dias')))
      cliente_manda(pdf(capa + datas, vigencia + exigencia))

      expect(ler['prazo_do_contrato']).to include('quantidade' => 3, 'unidade' => 'meses')
    end

    it 'um mês e 28 dias, do dia 31: o mês acaba no dia 1º seguinte, pela mesma regra da conta' do
      stub_const("#{described_class::Edital::Leitura}::PARTE", 100)
      dias = contrato['prazo_do_contrato'].merge('quantidade' => 28, 'unidade' => 'dias')
      modelo_le(contrato.merge('data_do_documento' => '2027-01-31', 'prazo_do_contrato' => dias),
                contrato.merge('data_do_documento' => '2027-01-31', 'prazo_do_contrato' => dias.merge('quantidade' => 1, 'unidade' => 'meses')))
      cliente_manda(pdf(capa + datas, vigencia + exigencia))

      expect(ler['prazo_do_contrato']).to include('quantidade' => 1, 'unidade' => 'meses')
    end

    it 'o início que o cliente disse compara os prazos de novo', :aggregate_failures do
      stub_const("#{described_class::Edital::Leitura}::PARTE", 100)
      mes = contrato['prazo_do_contrato'].merge('quantidade' => 1)
      modelo_le(contrato.merge('data_do_documento' => '2027-02-01', 'prazo_do_contrato' => mes),
                contrato.merge('data_do_documento' => '2027-02-01', 'prazo_do_contrato' => mes.merge('quantidade' => 29, 'unidade' => 'dias')))
      cliente_manda(pdf(capa + datas, vigencia + exigencia))

      expect(ler['prazo_do_contrato']).to include('quantidade' => 29, 'unidade' => 'dias')
      expect(ler(inicio_do_contrato: '2027-03-01')['garantias'].sole).to include('garantia_ate' => '2027-06-30')
    end

    { 'da assinatura e da ordem de serviço' => { 'conta_de' => 'ordem_de_servico' },
      'em dias úteis' => { 'quantidade' => 250, 'unidade' => 'dias_uteis' } }.each do |como, troca|
      it "prazos que não se comparam (#{como}): o cliente diz até quando o contrato vale", :aggregate_failures do
        stub_const("#{described_class::Edital::Leitura}::PARTE", 100)
        # A data escrita numa parte pode ser a do prazo mais curto: não vale.
        modelo_le(contrato.merge('fim' => '2027-01-31'), contrato.merge('prazo_do_contrato' => contrato['prazo_do_contrato'].merge(troca)))
        cliente_manda(pdf(capa + datas, vigencia + exigencia))
        resposta = ler

        expect(resposta['prazo_do_contrato']).to include('sem_comparar' => true)
        expect(resposta['prazos_do_contrato'].size).to eq(2)
        expect(resposta['garantias'].sole).to include('falta_para_a_data_final' => described_class::Edital::Prazo::FALTA_O_FIM)
        expect(ler(fim_do_contrato: '2027-02-28')['garantias'].sole).to include('garantia_ate' => '2027-05-29')
      end
    end

    it 'com prazos que não se comparam, a garantia contada do início também espera o fim do cliente', :aggregate_failures do
      stub_const("#{described_class::Edital::Leitura}::PARTE", 100)
      do_inicio = do_contrato.merge('prazo' => do_contrato['prazo'].merge('conta_de' => 'inicio_do_contrato'))
      da_ordem = contrato['prazo_do_contrato'].merge('conta_de' => 'ordem_de_servico')
      modelo_le(contrato.merge('garantias' => [do_inicio]), contrato.merge('garantias' => [do_inicio], 'prazo_do_contrato' => da_ordem))
      cliente_manda(pdf(capa + datas, vigencia + exigencia))

      expect(ler['garantias'].sole).to include('falta_para_a_data_final' => described_class::Edital::Prazo::FALTA_O_FIM)
      # O fim do cliente não diz de qual das duas partidas a garantia conta: antes, saía a conta da assinatura.
      %w[2027-02-28 2026-03-31].each do |fim|
        expect(ler(fim_do_contrato: fim)['garantias'].sole).to include('falta_para_a_data_final' => described_class::Edital::Prazo::FALTA_O_INICIO)
      end
      expect(ler(fim_do_contrato: '2026-03-31', inicio_do_contrato: '2026-02-10')['garantias'].sole).to include('garantia_ate' => '2026-05-11')
    end

    it 'a frase que acaba em número, com o número da cláusula seguinte logo depois, confere' do
      clausula = 'O seguro de execução preverá a retomada da obra, na forma da Lei nº 14.133/2021.'
      atencao = [{ 'o_que' => 'retomada', 'para' => 'assinar_o_contrato', 'arquivo' => 1, 'pagina' => 4, 'trecho' => clausula }]

      expect(ler_o_contrato(contrato.merge('atencao' => atencao), "#{clausula}\n22. Do foro.")['atencao'].sole)
        .to include('para' => 'assinar_o_contrato', 'conferido' => true)
    end

    it 'sem garantia exigida, não pergunta a vigência' do
      entrega = contrato['prazo_do_contrato'].merge('so_execucao' => true)

      expect(ler_o_contrato(contrato.merge('garantias' => [], 'prazo_do_contrato' => entrega))['observacao'])
        .to eq(described_class::Edital::Conferencia::SEM_GARANTIA)
    end

    it 'a garantia da licitação conta da entrega da proposta, a do documento ou a que o cliente disser', :aggregate_failures do
      prazo = { 'quantidade' => 90, 'unidade' => 'dias', 'conta_de' => 'entrega_da_proposta', 'trecho' => frase }
      modelo_le(lido.merge('garantias' => [item.merge('prazo' => prazo)]))
      cliente_manda(pdf(capa, frase))

      expect(ler['garantias'].sole).to include('falta_para_a_data_final' => described_class::Edital::Prazo::FALTA_A_PROPOSTA)
      expect(ler(entrega_da_proposta: '2026-12-28')['garantias'].sole).to include('garantia_ate' => '2027-03-28', 'conferido' => true)
    end
  end

  describe 'o link da licitação no PNCP' do
    let(:link) { "https://pncp.gov.br/app/editais/#{AkadGarantia::ORGAO}/2026/12" }
    let(:compra) { "orgaos/#{AkadGarantia::ORGAO}/compras/2026/12" }
    let(:no_portal) do
      { orgaoEntidade: { razaoSocial: 'MUNICIPIO DE VALE SERENO' }, modalidadeNome: 'Pregão - Eletrônico', numeroCompra: '012', anoCompra: 2026,
        objetoCompra: 'Reforma da escola', valorTotalEstimado: 500_000.0, situacaoCompraNome: 'Divulgada no PNCP',
        dataPublicacaoPncp: '2026-12-01T10:00:00', dataEncerramentoProposta: '2026-12-28T09:30:00' }
    end
    let(:do_pdf) { "https://pncp.gov.br/pncp-api/v1/#{compra}/arquivos/1" }
    let(:edital) { { statusAtivo: true, tipoDocumentoId: 2, sequencialDocumento: 1, titulo: 'Edital' } }

    def pncp_responde(arquivos: [edital], conteudo: pdf(capa, frase))
      fonte_responde("https://pncp.gov.br/api/consulta/v1/#{compra}", no_portal)
      fonte_responde("https://pncp.gov.br/api/pncp/v1/#{compra}/arquivos", arquivos)
      stub_request(:get, do_pdf).to_return(status: 200, body: conteudo)
    end

    it 'lê o edital, o dado do portal vale mais que a leitura, e a segunda vez sai do cache', :aggregate_failures do
      pncp_responde(arquivos: [{ statusAtivo: true, tipoDocumentoId: 7, sequencialDocumento: 9, titulo: 'Estudo técnico' }, edital])

      primeira = ler(link_do_edital: link)
      segunda = ler(link_do_edital: link)

      expect(primeira).to include('quem_pede' => 'MUNICIPIO DE VALE SERENO', 'valor_do_documento' => 500_000.0,
                                  'data_do_documento' => '2026-12-01', 'entrega_ate' => '2026-12-28 09:30')
      expect(primeira['garantias'].sole).to include('valor_da_garantia' => 5000.0, 'pagina' => 2, 'conferido' => true)
      expect(segunda).to eq(primeira)
      expect(a_request(:get, do_pdf)).to have_been_made.once
      expect(modelo).to have_received(:create).once
    end

    it 'os arquivos vieram num zip: abre os PDFs de dentro' do
      zip = Zip::OutputStream.write_buffer do |saida|
        saida.put_next_entry('anexos/edital.pdf')
        saida.write(pdf(capa, frase))
        saida.put_next_entry('planilha.xlsx')
        saida.write('nada')
      end
      pncp_responde(conteudo: zip.string)

      expect(ler(link_do_edital: link)['garantias'].sole).to include('arquivo' => 'edital.pdf', 'conferido' => true)
    end

    it 'um dos arquivos não abre: lê o outro, não diz que não há garantia e tenta de novo depois', :aggregate_failures do
      modelo_le(lido.merge('garantias' => []))
      pncp_responde(arquivos: [edital, edital.merge(sequencialDocumento: 2, tipoDocumentoId: 4)])
      stub_request(:get, "https://pncp.gov.br/pncp-api/v1/#{compra}/arquivos/2").to_return(status: 200, body: 'não é PDF')

      expect(ler(link_do_edital: link)).to include('observacao' => described_class::Edital::Conferencia::INCOMPLETA)
      travel_to(11.minutes.from_now) { ler(link_do_edital: link) }
      expect(a_request(:get, do_pdf)).to have_been_made.twice
    end

    it 'sem arquivo que abra: conta o que o órgão informou e pede o edital', :aggregate_failures do
      pncp_responde(conteudo: 'não é PDF')

      expect(ler(link_do_edital: link)).to include('objeto' => 'Reforma da escola', 'garantias' => [], 'observacao' => described_class::SO_O_PORTAL)
      expect(modelo).not_to have_received(:create)
    end

    it 'a licitação não existe, ou o link é de outro site: pede o PDF, e o link do cliente nunca é aberto', :aggregate_failures do
      stub_request(:get, "https://pncp.gov.br/api/consulta/v1/#{compra}").to_return(status: 404, body: '{}')
      expect(ler(link_do_edital: link)).to include(described_class::TEXTO_DO_LINK)

      de_outro = 'https://pncp.gov.br.exemplo.test/app/editais/11222333000181/2026/12'
      expect(ler(link_do_edital: de_outro)).to include(described_class::TEXTO_DO_LINK)
      expect(a_request(:get, de_outro)).not_to have_been_made
    end

    it 'a retificação vem antes do edital, e a resposta em outro formato não derruba o turno', :aggregate_failures do
      retificado = { tipoDocumentoId: 2, sequencialDocumento: 5, titulo: 'Edital retificado' }
      pncp_responde(arquivos: [edital, retificado])
      stub_request(:get, do_pdf.sub('arquivos/1', 'arquivos/5')).to_return(status: 200, body: pdf(capa, frase))
      expect(ler(link_do_edital: link)['garantias'].sole).to include('arquivo' => 'Edital retificado')

      Rails.cache.clear
      fonte_responde("https://pncp.gov.br/api/consulta/v1/#{compra}", [])
      expect(ler(link_do_edital: link)).to include(described_class::TEXTO_INDISPONIVEL)
    end

    it 'a retificação escaneada é lida antes do edital em texto' do
      pncp_responde(arquivos: [edital, edital.merge(sequencialDocumento: 5, titulo: 'Edital retificado')])
      stub_request(:get, do_pdf.sub('arquivos/1', 'arquivos/5')).to_return(status: 200, body: pdf(nil))
      tipos = []
      allow(modelo).to receive(:create) do |pedido|
        tipos << pedido[:input].sole[:content].last[:type]
        { text: lido.to_json }
      end
      ler(link_do_edital: link)

      expect(tipos).to eq(%w[input_file input_text])
    end

    it 'o portal fora do ar não vira "não existe"' do
      fonte_fora("https://pncp.gov.br/api/consulta/v1/#{compra}")

      expect(ler(link_do_edital: link)).to include(described_class::TEXTO_INDISPONIVEL)
    end

    it 'aceita o link com e sem https, e o número de controle', :aggregate_failures do
      pncp = described_class::Edital::Pncp
      [link, link.delete_prefix('https://'), "#{link}?pagina=1", "#{AkadGarantia::ORGAO}-1-000012/2026"].each do |texto|
        expect(pncp.compra(texto)&.chave).to eq("#{AkadGarantia::ORGAO}-2026-12"), texto
      end
      ['', 'edital 12', 'https://pncp.gov.br/app/contratos/1', "#{AkadGarantia::ORGAO}-2-000012/2026"].each { |texto| expect(pncp.compra(texto)).to be_nil, texto }
    end
  end
end
