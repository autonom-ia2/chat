require 'rails_helper'

# #3967 — conferir a empresa e cotar a garantia. A Akad e as fontes públicas são de mentira (`AkadGarantia`).
RSpec.describe Autonomia::Agents::Tools::Native::CotarSeguroGarantia do
  include AkadGarantia

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:conversa) { create(:conversation, account: account, assignee: nil) }
  let(:agente) { Autonomia::Agents::Agent.create!(account: account, name: 'Garantia', agent_type: 'custom') }
  let(:ordem) { [] }
  let(:turno) { novo_turno }
  let(:cotacoes) { Autonomia::Agents::CotacaoDeGarantia }

  around { |exemplo| no_ambiente_da_akad { exemplo.run } }

  before do
    enable_test_encryption!
    travel_to Time.utc(2026, 12, 16, 15, 0, 0)
    acesso_akad(agente)
  end

  def novo_turno
    Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil)
  end

  def cotar(argumentos = licitacao, entrega: turno)
    saida = described_class.new(agent: agente, params: argumentos, delivery: entrega).call
    saida.start_with?('{') ? JSON.parse(saida) : saida
  end

  def conferir(**argumentos)
    saida = Autonomia::Agents::Tools::Native::ConferirEmpresaGarantia
            .new(agent: agente, params: { 'cnpj_da_empresa' => AkadGarantia::EMPRESA }.merge(argumentos.transform_keys(&:to_s)), delivery: turno).call
    saida.start_with?('{') ? JSON.parse(saida) : saida
  end

  def empresa(**troca)
    grupo = troca.delete(:grupo).to_h.transform_keys(&:to_s)
    akad_fixture('empresas').map do |item|
      item.merge(troca.transform_keys(&:to_s)).merge('businessGroupFirm' => item['businessGroupFirm'].merge(grupo))
    end
  end

  def notas
    conversa.messages.where(private: true).pluck(:content)
  end

  describe 'cotar' do
    it 'devolve o preço e as datas prontos, marca a minuta e guarda a cotação sem dado de pessoa em claro', :aggregate_failures do
      stub_akad(ordem: ordem)

      saida = cotar

      expect(ordem).to eq(%i[login empresas corretora cotacao minuta])
      expect(saida).to include('modalidade' => 'licitante', 'preco_a_vista' => 'R$ 250,00', 'valor_garantido' => 'R$ 12.000,00',
                               'comeca_em' => '20/12/2026', 'termina_em' => '20/06/2027', 'numero_da_minuta' => AkadGarantia::MINUTA,
                               'pdf_vai_junto' => true, 'quem_pede' => 'MUNICIPIO DE VALE SERENO')
      expect(saida['parcelas'].last).to eq('vezes' => 2, 'valor_de_cada' => 'R$ 125,00')
      expect(saida.keys).not_to include('emissao', 'prazo_minimo_de_90_dias')
      expect(turno.cartoes).to eq([described_class::Minuta.cartao(cotacoes.sole)])
      expect(cotacoes.sole.cotacao.to_json).not_to include('VALE SERENO', '33.33', '1000000.0')
    end

    it 'manda à Akad a corretora, o órgão com o endereço e a garantia', :aggregate_failures do
      pedidos = stub_akad

      cotar

      corpo = nil
      expect(pedidos[:cotacao].with { |pedido| corpo = JSON.parse(pedido.body) }).to have_been_requested.once
      expect(corpo).to include('OperationCode' => 'PROTECTOR_LICITANTE', 'TakerData' => { 'Cnpj' => AkadGarantia::EMPRESA }, 'EconomicGroupId' => 502,
                               'BrokerIdentityPartyAdmin' => 'corretora-teste',
                               'BrokerageFirmList' => [{ 'id' => 1, 'name' => 'Corretora Exemplo', 'susepNumber' => '000000001',
                                                         'percentage' => '100' }])
      expect(corpo['PersonalData']).to include('Identity' => AkadGarantia::ORGAO, 'ZipCode' => '01000-000', 'Address' => 'RUA DAS ACACIAS',
                                               'City' => 'VALE SERENO', 'PhoneNumber' => '(11) 3000 0000', 'Email' => '')
      expect(corpo['RiskAnalysis'].pluck('answer')).to eq(['12000.0', '1', '2026-12-20T03:00:00.000Z', '2027-06-20T03:00:00.000Z'])
    end

    it 'o contrato com empresa privada e o contrato com estatal vão por modalidades diferentes', :aggregate_failures do
      contrato = { modalidade: 'executante', tipo_de_contrato: 'servico', cobertura_trabalhista: false }
      pedidos = stub_akad
      codigos = []
      pedidos[:cotacao].with { |pedido| codigos << JSON.parse(pedido.body)['OperationCode'] }

      stub_orgao(codigo_natureza_juridica: 2062)
      cotar(licitacao(**contrato))
      Rails.cache.clear
      stub_orgao(codigo_natureza_juridica: 2038)
      cotar(licitacao(**contrato, cobertura_trabalhista: true), entrega: novo_turno)

      expect(codigos.uniq).to eq(%w[PROTECTOR_EXECUTANTE_PR PROTECTOR_EXECUTANTE])
    end

    # #3984: a multa já faz parte da garantia de órgão público; entre empresas, quem inclui é a equipe.
    it 'multa entre empresas não cota e avisa a equipe; com órgão público, cota', :aggregate_failures do
      contrato = licitacao(modalidade: 'executante', tipo_de_contrato: 'servico', cobertura_trabalhista: false, cobertura_de_multas: true)
      pedidos = stub_akad
      stub_orgao(codigo_natureza_juridica: 2062)

      expect(cotar(contrato)).to eq(described_class::TEXTO_DA_MULTA)
      expect(pedidos[:cotacao]).not_to have_been_requested
      expect(notas.sole).to include('cobertura de multas', 'R$ 12.000,00')

      Rails.cache.clear
      stub_orgao
      expect(cotar(contrato)).to include('modalidade' => 'executante')
    end

    it 'sem arquivo, a soma dos dias depois do contrato é do servidor', :aggregate_failures do
      contrato = licitacao(modalidade: 'executante', tipo_de_contrato: 'servico', cobertura_trabalhista: false, fim: '2027-12-31')
      stub_akad

      expect(cotar(contrato.merge('dias_depois_do_fim' => 90))).to include('termina_em' => '30/03/2028')
      expect(cotar(contrato.merge('dias_depois_do_fim' => 9_000), entrega: novo_turno)).to include('fim').and(be_a(String))
    end

    it 'o fim suposto continua a confirmar quando o cliente muda só os dias depois dele' do
      contrato = licitacao(modalidade: 'executante', tipo_de_contrato: 'servico', cobertura_trabalhista: false, fim: '2027-12-31')
      stub_akad
      cotar(contrato.merge('dias_depois_do_fim' => 90, 'supostos' => %w[fim]))
      cotar(contrato.merge('dias_depois_do_fim' => 60), entrega: novo_turno)

      expect(cotacoes.order(:id).last.cotacao['garantia']).to include('supostos' => { 'fim' => '2027-12-31' })
    end

    it 'a multa que aparece depois tira de circulação a minuta de antes', :aggregate_failures do
      contrato = licitacao(modalidade: 'executante', tipo_de_contrato: 'servico', cobertura_trabalhista: false)
      stub_akad
      stub_orgao(codigo_natureza_juridica: 2062)
      cotar(contrato)
      expect(cotacoes.sole).not_to be_vencida

      expect(cotar(contrato.merge('cobertura_de_multas' => true))).to eq(described_class::TEXTO_DA_MULTA)
      expect(cotacoes.sole).to be_vencida
    end

    it 'o número do contrato saiu: a minuta com o da licitação deixa de valer, e a emissão fica com a equipe', :aggregate_failures do
      contrato = licitacao(modalidade: 'executante', tipo_de_contrato: 'servico', cobertura_trabalhista: false)
      stub_akad
      cotar(contrato)
      cotar(contrato.merge('numero_do_documento' => 'Contrato 57/2026', 'numero_anterior' => contrato['numero_do_documento']))

      antiga, nova = cotacoes.order(:id).to_a
      expect([antiga, nova].map(&:vencida?)).to eq([true, false])
      expect(nova.cotacao).to include('chave_anterior' => antiga.chave_da_garantia,
                                      'garantia' => include('numero_trocado' => true, 'numero_anterior' => contrato['numero_do_documento']))

      # O processo caiu antes de aposentar a antiga: a repetição do mesmo pedido termina o serviço.
      antiga.update!(expira_em: 1.day.from_now)
      expect(cotar(contrato.merge('numero_do_documento' => 'Contrato 57/2026', 'numero_anterior' => contrato['numero_do_documento']),
                   entrega: novo_turno)).to include('emissao' => 'precisa_da_equipe')
      expect(antiga.reload).to be_vencida

      # Refeita com outro valor e sem o número de antes, continua com a equipe.
      cotar(contrato.merge('numero_do_documento' => 'Contrato 57/2026', 'valor_da_garantia' => 11_000), entrega: novo_turno)
      expect(cotacoes.order(:id).last.cotacao['garantia']).to include('numero_trocado' => true)

      # E noutra conversa da conta também: a do número de antes pode ter saído.
      outra = create(:conversation, account: account, assignee: nil)
      noutra = Autonomia::Agents::Tools::Delivery.new(conversation: outra, agent_inbox: nil)
      cotar(contrato.merge('numero_do_documento' => 'Contrato 57/2026'), entrega: noutra)
      expect(cotacoes.where(conversation: outra).sole.cotacao['garantia'])
        .to include('numero_trocado' => true, 'numero_anterior' => contrato['numero_do_documento'])
    end

    it 'o número de antes que nunca foi cotado não é troca: o modelo só repetiu o número' do
      stub_akad
      cotar(licitacao(modalidade: 'executante', tipo_de_contrato: 'servico', cobertura_trabalhista: false, numero_anterior: 'Pregão 1/2020'))

      expect(cotacoes.sole.cotacao['garantia']).not_to have_key('numero_trocado')
    end

    it 'a multa que chega junto com o número do contrato aposenta também a minuta do número de antes', :aggregate_failures do
      contrato = licitacao(modalidade: 'executante', tipo_de_contrato: 'servico', cobertura_trabalhista: false)
      stub_akad
      stub_orgao(codigo_natureza_juridica: 2062)
      cotar(contrato)

      definitivo = contrato.merge('numero_do_documento' => 'Contrato 57/2026', 'numero_anterior' => contrato['numero_do_documento'],
                                  'cobertura_de_multas' => true)
      expect(cotar(definitivo)).to eq(described_class::TEXTO_DA_MULTA)
      expect(cotacoes.sole).to be_vencida
    end

    it 'campos novos ausentes não mudam a chave do pedido feita antes deles' do
      canonico = Autonomia::Agents::Tools::Native::SeguroGarantia::PedidoDeGarantia.new(licitacao).canonico

      expect(canonico.keys).not_to include('cobertura_de_multas', 'exigencia_a_conferir', 'supostos', 'numero_anterior', 'acao', 'acrescimo',
                                           'cda', 'tributo', 'auto_de_infracao')
    end

    it 'na licitação, outro número é outro edital: a minuta de antes continua valendo', :aggregate_failures do
      stub_akad
      cotar
      cotar(licitacao(numero_do_documento: 'Pregão 99/2026', numero_anterior: licitacao['numero_do_documento']), entrega: novo_turno)

      expect(cotacoes.order(:id).map(&:vencida?)).to eq([false, false])
      expect(cotacoes.order(:id).last.cotacao).not_to have_key('chave_anterior')
    end

    it 'a exigência a conferir muda a cotação, deixa a emissão com a equipe e não some na cotação refeita', :aggregate_failures do
      stub_akad
      expect(cotar).not_to have_key('emissao')

      expect(cotar(licitacao(exigencia_a_conferir: true))).to include('emissao' => 'precisa_da_equipe')
      expect(cotacoes.order(:id).last.cotacao['garantia']).to include('exigencia' => true)

      expect(cotar(licitacao(valor_da_garantia: 11_000), entrega: novo_turno)).to include('emissao' => 'precisa_da_equipe')
      expect(cotacoes.order(:id).last.cotacao['garantia']).to include('exigencia' => true)
    end

    it 'o suposto fica guardado com o valor usado até a emissão; o que nunca se supõe volta para perguntar', :aggregate_failures do
      stub_akad
      expect(cotar(licitacao(supostos: %w[inicio cnpj_da_empresa]))).to include('cnpj_da_empresa').and(be_a(String))
      expect(cotacoes.count).to eq(0)

      cotar
      expect(cotar(licitacao(supostos: %w[inicio]), entrega: novo_turno)).to include('supostos' => { 'inicio' => '2026-12-20' })
      expect(cotacoes.count).to eq(2)

      cotar(licitacao(valor_da_garantia: 11_000), entrega: novo_turno)
      expect(cotacoes.order(:id).last.cotacao['garantia']).to include('supostos' => { 'inicio' => '2026-12-20' })

      # O cliente disse outro início: deixa de ser suposto.
      cotar(licitacao(valor_da_garantia: 11_000, inicio: '2026-12-22'), entrega: novo_turno)
      expect(cotacoes.order(:id).last.cotacao['garantia']).not_to have_key('supostos')
    end

    it 'o valor do depósito só se supõe no recurso', :aggregate_failures do
      pedido = Autonomia::Agents::Tools::Native::SeguroGarantia::PedidoDeGarantia

      expect(pedido.new(recursal(supostos: %w[valor_da_garantia])).supostos.keys).to eq(%w[valor_da_garantia])
      expect(pedido.new(licitacao(supostos: %w[valor_da_garantia])).supostos).to be_empty
      expect(pedido.new(licitacao(supostos: ['', 'valor_da_garantia', 'valor_da_garantia'])).faltando).to eq(%w[valor_da_garantia])
    end

    it 'o fim antes do início não se esconde atrás dos dias a mais' do
      contrato = licitacao(modalidade: 'executante', tipo_de_contrato: 'servico', cobertura_trabalhista: false,
                           inicio: '2027-02-01', fim: '2027-01-31', dias_depois_do_fim: 90)
      stub_akad

      expect(cotar(contrato)).to include('fim').and(be_a(String))
    end

    it 'o mesmo CNPJ dos dois lados é troca na leitura: pede o de quem exige a garantia' do
      stub_akad(ordem: ordem)

      expect(cotar(licitacao(documento_de_quem_pede: AkadGarantia::EMPRESA))).to include('documento_de_quem_pede')
      expect(ordem).to be_empty
    end

    it 'o mesmo pedido de novo não cota outra vez; com a minuta já na conversa, não manda de novo', :aggregate_failures do
      stub_akad(ordem: ordem)
      cotar
      ordem.clear

      expect(cotar(entrega: novo_turno)).to include('pdf_vai_junto' => true)
      minuta_na_conversa(cotacoes.sole)
      outro = novo_turno
      expect(cotar(entrega: outro)).to include('pdf_vai_junto' => false, 'ja_enviado' => true)
      expect(outro.cartoes).to be_empty
      expect(ordem).to be_empty
    end

    # A emissão só aceita a última cotação de cada garantia: devolver a antiga deixaria o cliente sem como fechar.
    it 'mudou o valor e voltou atrás: cota de novo, e a nova é a que vale', :aggregate_failures do
      stub_akad
      cotar
      cotar(licitacao(valor_da_garantia: 9_000))
      cotar

      expect(cotacoes.count).to eq(3)
      expect(cotacoes.pluck(:chave_da_garantia).uniq.size).to eq(1)
    end

    it 'o CNPJ sem CEP na fonte: não manda um endereço inventado', :aggregate_failures do
      pedidos = stub_akad
      stub_orgao(cep: nil)

      expect(cotar).to eq(Autonomia::Agents::Tools::Native::SeguroGarantia::FalhasDaGarantia::TEXTO_NAO_ENCONTRADO)
      expect(pedidos[:cotacao]).not_to have_been_requested
    end

    it 'a corretora trocou a senha no meio: a recusa da antiga não derruba o acesso novo' do
      stub_akad
      stub_request(:post, "#{AkadGarantia::API}/security/connect/token").to_return(status: 400, body: { error: 'invalid_grant' }.to_json)
      agente.acesso_da_seguradora
      Autonomia::Agents::AcessoDaSeguradora.find(agente.acesso_da_seguradora.id).update!(senha: 'outra-senha', updated_at: 1.minute.from_now)

      cotar

      expect(Autonomia::Agents::AcessoDaSeguradora.sole.estado).to eq('ok')
    end

    it 'a minuta falhou: o preço sai assim mesmo, e o mesmo pedido tenta a minuta de novo', :aggregate_failures do
      stub_akad(minuta: 500)
      expect(cotar).to include('preco_a_vista' => 'R$ 250,00', 'pdf_vai_junto' => false)

      stub_akad(ordem: ordem)
      expect(cotar(entrega: novo_turno)).to include('pdf_vai_junto' => true)
      expect(ordem).to eq(%i[minuta])
    end

    it 'recursal a favor de uma pessoa: cota com o endereço pelo CEP, soma os 30%, e avisa que a emissão é com a equipe', :aggregate_failures do
      endereco = { 'logradouro' => 'Avenida Paulista', 'bairro' => 'Bela Vista', 'cidade' => 'São Paulo', 'uf' => 'SP' }
      allow(Autonomia::Agents::Tools::Native::SeguroViagem::EnderecoDoCep).to receive(:buscar).and_return(endereco)
      pedidos = stub_akad

      saida = cotar(recursal)

      corpo = nil
      expect(pedidos[:cotacao].with { |pedido| corpo = JSON.parse(pedido.body) }).to have_been_requested.once
      expect(corpo['PersonalData']).to include('Identity' => AkadGarantia::CPF, 'Number' => '10', 'ZipCode' => '01310-100', 'State' => 'SP')
      expect(corpo['RiskAnalysis'].pluck('answer')).to eq(['10000.0', '1', '30', '2026-12-20T03:00:00.000Z', '1'])
      expect(saida).to include('emissao' => 'precisa_da_equipe', 'termina_em' => '20/12/2029')
      expect(cotacoes.sole.cotacao.to_json).not_to include(AkadGarantia::CPF, 'Fulana')
    end

    # #4021: as quatro judiciais e o adiantamento, com os corpos conferidos na homologação da Akad em 21/12/2026.
    it 'cível: vale 2 anos, a outra parte e a vara vão no processo, e a Akad recebe o acréscimo de 30% à parte', :aggregate_failures do
      pedidos = stub_akad

      saida = cotar(judicial('civel'))

      corpo = nil
      expect(pedidos[:cotacao].with { |pedido| corpo = JSON.parse(pedido.body) }).to have_been_requested.once
      expect(corpo).to include('OperationCode' => 'PROTECTOR_CIVEL', 'ContractData' => nil)
      expect(corpo['PolicyData']).to include('ContractName' => '5001234-56.2026.4.03.6100', 'OtherPart' => 'CONSTRUTORA EXEMPLO LTDA',
                                             'Claimant' => '1ª Vara de Execuções Fiscais de São Paulo', 'ActiveDebtCertificate' => nil)
      expect(corpo['RiskAnalysis'].pluck('answer'))
        .to eq(['20000.0', '1', '30', '2026-12-20T03:00:00.000Z', '2028-12-20T03:00:00.000Z', '2026-12-20T03:00:00.000Z'])
      # A Akad não escreve a vara na apólice cível: a equipe acerta antes de emitir.
      expect(saida).to include('termina_em' => '20/12/2028', 'emissao' => 'precisa_da_equipe', 'pdf_vai_junto' => true)
      expect(notas.sole).to include('1ª Vara de Execuções Fiscais de São Paulo')
    end

    it 'execução fiscal: sempre 5 anos, a CDA, o tributo e a vara no processo, e o acréscimo que a decisão manda', :aggregate_failures do
      pedidos = stub_akad

      saida = cotar(judicial('execucao_fiscal', anos: 3, acrescimo: 20))

      corpo = nil
      expect(pedidos[:cotacao].with { |pedido| corpo = JSON.parse(pedido.body) }).to have_been_requested.once
      expect(corpo['OperationCode']).to eq('PROTECTOR_EXECUCAO_FISCAL')
      expect(corpo['PolicyData']).to include('Claimant' => '1ª Vara de Execuções Fiscais de São Paulo', 'TaxInDiscussion' => 'IPI',
                                             'ActiveDebtCertificate' => '80.2.26.000123-45', 'OtherPart' => nil, 'ViolationNotice' => nil)
      expect(corpo['RiskAnalysis'].pluck('answer').values_at(1, 2, 4)).to eq(['1', '20', '2031-12-20T03:00:00.000Z'])
      expect(saida).to include('termina_em' => '20/12/2031')
    end

    it 'fiscal antecipatória: o auto de infração vai no processo, sem vara', :aggregate_failures do
      pedidos = stub_akad

      cotar(judicial('fiscal_antecipatoria', acao: 'anulatoria'))

      corpo = nil
      expect(pedidos[:cotacao].with { |pedido| corpo = JSON.parse(pedido.body) }).to have_been_requested.once
      expect(corpo['OperationCode']).to eq('PROTECTOR_FISCAL_ANTECIPATORIA')
      expect(corpo['PolicyData']).to include('ViolationNotice' => '0815600-2026-00123', 'TaxInDiscussion' => 'IPI', 'Claimant' => nil,
                                             'ActiveDebtCertificate' => '80.2.26.000123-45')
      expect(corpo['RiskAnalysis'].pluck('answer')[1]).to eq('3')
    end

    it 'trabalhista a favor de uma pessoa: cota com o endereço pelo CEP e avisa que a emissão é com a equipe', :aggregate_failures do
      endereco = { 'logradouro' => 'Avenida Paulista', 'bairro' => 'Bela Vista', 'cidade' => 'São Paulo', 'uf' => 'SP' }
      allow(Autonomia::Agents::Tools::Native::SeguroViagem::EnderecoDoCep).to receive(:buscar).and_return(endereco)
      pedidos = stub_akad
      pessoa = { documento_de_quem_pede: AkadGarantia::CPF, nome_de_quem_pede: 'Fulana de Teste', cep_de_quem_pede: '01310-100',
                 numero_de_quem_pede: '10' }

      saida = cotar(judicial('trabalhista', **pessoa))

      corpo = nil
      expect(pedidos[:cotacao].with { |pedido| corpo = JSON.parse(pedido.body) }).to have_been_requested.once
      expect(corpo['OperationCode']).to eq('PROTECTOR_TRABALHISTA')
      expect(corpo['PersonalData']).to include('Identity' => AkadGarantia::CPF, 'ZipCode' => '01310-100')
      expect(saida).to include('emissao' => 'precisa_da_equipe', 'termina_em' => '20/12/2029')
      expect(cotacoes.sole.cotacao.to_json).not_to include(AkadGarantia::CPF, 'Fulana')
    end

    it 'nas fiscais quem recebe é sempre o órgão: um CPF é pedido de novo', :aggregate_failures do
      stub_akad(ordem: ordem)

      expect(cotar(judicial('execucao_fiscal', documento_de_quem_pede: AkadGarantia::CPF))).to include('documento_de_quem_pede')
      expect(ordem).to be_empty
    end

    it 'a ação é de outra judicial, falta a vara ou a CDA: pede de novo, sem chamar nada', :aggregate_failures do
      stub_akad(ordem: ordem)

      expect(cotar(judicial('civel', acrescimo: -1, acao: 'execucao_fiscal'))).to include('acao, acrescimo')
      expect(cotar(judicial('civel', tribunal: nil))).to include('tribunal')
      expect(cotar(judicial('trabalhista', tribunal: nil))).to include('tribunal')
      expect(cotar(judicial('execucao_fiscal', cda: ''))).to include('cda')
      expect(ordem).to be_empty
    end

    # #4061: perguntar de novo o percentual que o cliente já disse não leva a lugar nenhum.
    it 'o acréscimo passa de 30: manda montar o caso para a equipe, mesmo faltando outro dado', :aggregate_failures do
      stub_akad(ordem: ordem)

      expect(cotar(judicial('civel', acrescimo: 35, tribunal: nil))).to eq(format(described_class::TEXTO_DO_ACRESCIMO, caso: 'judicial_civel'))
      expect(cotar(judicial('trabalhista', acrescimo: '30.5'))).to include('caso execucao_trabalhista')
      expect(cotar(judicial('fiscal_antecipatoria', acrescimo: 50))).to include('caso judicial_fiscal')
      expect(ordem).to be_empty
    end

    it 'número de processo cortado, com a vara junto ou sem número: nada é cotado, e o modelo sabe o que mandar', :aggregate_failures do
      stub_akad(ordem: ordem)

      ['5001234-56.2026', '5001234-56.2026.4.03.6100, 1ª Vara', 'a distribuir'].each do |numero|
        expect(cotar(judicial('execucao_fiscal', numero_do_documento: numero))).to include(described_class::TEXTO_DO_PROCESSO, 'caso judicial_fiscal')
        expect(cotar(recursal(numero_do_documento: numero))).to include(described_class::TEXTO_DO_PROCESSO, 'caso outra')
      end
      # Quem não tem o número não fica preso na pergunta.
      expect(cotar(judicial('civel', numero_do_documento: nil))).to include('chame montar_caso_garantia com caso judicial_civel')
      expect(cotar(judicial('fiscal_antecipatoria', numero_do_documento: 'a distribuir')))
        .to include(described_class::TEXTO_DO_ADMINISTRATIVO, 'caso judicial_fiscal')
      expect(cotar(licitacao(numero_do_documento: nil))).not_to include('processo')
      expect(ordem).to be_empty
    end

    it 'o número do processo vai na apólice só ele, no formato da Justiça' do
      pedidos = stub_akad

      cotar(judicial('civel', numero_do_documento: '50012345620264036100 da Vara Cível de Campinas'))

      corpo = nil
      expect(pedidos[:cotacao].with { |pedido| corpo = JSON.parse(pedido.body) }).to have_been_requested.once
      expect(corpo['PolicyData']).to include('ContractName' => '5001234-56.2026.4.03.6100')
    end

    it 'a fiscal antecipatória aceita o número do processo administrativo' do
      stub_akad

      expect(cotar(judicial('fiscal_antecipatoria', numero_do_documento: '10880.123456/2026-11')))
        .to include('numero_do_documento' => '10880.123456/2026-11')
    end

    it 'saiu o número do processo judicial: a minuta com o do administrativo deixa de valer, e a emissão fica com a equipe', :aggregate_failures do
      stub_akad
      cotar(judicial('fiscal_antecipatoria', numero_do_documento: '10880.123456/2026-11'))

      expect(cotar(judicial('execucao_fiscal', numero_anterior: '10880.123456/2026-11'), entrega: novo_turno))
        .to include('emissao' => 'precisa_da_equipe')
      expect(cotacoes.order(:id).map(&:vencida?)).to eq([true, false])
      expect(cotacoes.order(:id).last.cotacao['garantia']).to include('numero_trocado' => true, 'numero_anterior' => '10880.123456/2026-11')
    end

    it 'saiu o número, e o modelo deu outro nome à garantia: a troca vale do mesmo jeito', :aggregate_failures do
      stub_akad
      cotar(judicial('fiscal_antecipatoria', numero_do_documento: '10880.123456/2026-11', cda: nil))

      expect(cotar(judicial('execucao_fiscal', numero_anterior: '10880.123456/2026-11', outra_garantia: 'execução fiscal'), entrega: novo_turno))
        .to include('emissao' => 'precisa_da_equipe')
      expect(cotacoes.order(:id).map(&:vencida?)).to eq([true, false])
      expect(cotacoes.order(:id).last.cotacao['garantia']).to include('numero_trocado' => true)
    end

    it 'a mesma CDA com outro número de processo, sem o modelo ligar os dois: a emissão fica com a equipe, noutra conversa também',
       :aggregate_failures do
      stub_akad
      expect(cotar(judicial('fiscal_antecipatoria', numero_do_documento: '10880.123456/2026-11'))).not_to have_key('emissao')

      outra = create(:conversation, account: account, assignee: nil)
      noutra = Autonomia::Agents::Tools::Delivery.new(conversation: outra, agent_inbox: nil)
      expect(cotar(judicial('execucao_fiscal', cda: '80 2 26 000123-45'), entrega: noutra)).to include('emissao' => 'precisa_da_equipe')
      expect(cotar(judicial('execucao_fiscal', numero_do_documento: '5009999-56.2026.4.03.6100', cda: '80.2.26.000999-45'), entrega: noutra))
        .not_to have_key('emissao')
    end

    it 'uma das CDAs da primeira basta, e ela não some na cotação refeita sem o número da dívida', :aggregate_failures do
      stub_akad
      antecipatoria = { numero_do_documento: '10880.123456/2026-11', auto_de_infracao: nil }
      cotar(judicial('fiscal_antecipatoria', **antecipatoria, cda: '80.2.26.000999-10, 80.2.26.000123-45'))
      cotar(judicial('fiscal_antecipatoria', **antecipatoria, cda: nil), entrega: novo_turno)
      expect(cotacoes.order(:id).last.cotacao.dig('garantia', 'dividas').size).to eq(2)

      expect(cotar(judicial('execucao_fiscal'), entrega: novo_turno)).to include('emissao' => 'precisa_da_equipe')
    end

    it 'a dívida já emitida conta mesmo com a conversa da emissão apagada' do
      stub_akad
      Autonomia::Agents::EmissaoDeGarantia.create!(account: account, chave_da_garantia: 'g-antiga', estado: 'emitida', tentativa: 't', parcelas: 1,
                                                   tentada_em: 1.day.ago, proposta: { 'dividas' => ['cda:12345678:8022600012345'] })

      expect(cotar(judicial('execucao_fiscal'))).to include('emissao' => 'precisa_da_equipe')
    end

    it 'o acréscimo conta no que a empresa tem liberado: 20 mil com 30% não cabem em 25 mil', :aggregate_failures do
      stub_akad(ordem: ordem, empresas: empresa(grupo: { balance: 25_000.0 }))

      expect(cotar(judicial('civel'))).to eq(described_class::TEXTO_DO_VALOR)
      expect(ordem).not_to include(:cotacao)
    end

    # A identidade é a do processo: outro acréscimo é outra cotação da mesma garantia, e só uma pode ser emitida.
    it 'outra ação ou outro acréscimo é outra cotação, da mesma garantia', :aggregate_failures do
      pedido = Autonomia::Agents::Tools::Native::SeguroGarantia::PedidoDeGarantia
      pedidos = [{}, { acao: 'execucao' }, { acrescimo: 10 }].map { |troca| pedido.new(judicial('civel', **troca)) }

      expect(pedidos.map(&:identidade).uniq.size).to eq(1)
      expect(pedidos.map(&:canonico).uniq.size).to eq(3)
    end

    it 'a cotação com outro acréscimo toma o lugar da anterior', :aggregate_failures do
      stub_akad

      cotar(judicial('civel'))
      cotar(judicial('civel', acrescimo: 20))

      expect(cotacoes.count).to eq(2)
      expect(cotacoes.pluck(:chave_da_garantia).uniq.size).to eq(1)
    end

    it 'fiscal antecipatória: o auto e a CDA vão quando ele tem, e nenhum dos dois é exigido', :aggregate_failures do
      pedidos = stub_akad

      cotar(judicial('fiscal_antecipatoria', auto_de_infracao: nil, cda: nil))

      corpo = nil
      expect(pedidos[:cotacao].with { |pedido| corpo = JSON.parse(pedido.body) }).to have_been_requested.once
      expect(corpo['PolicyData']).to include('ViolationNotice' => nil, 'ActiveDebtCertificate' => nil, 'TaxInDiscussion' => 'IPI')
    end

    it 'o adiantamento de contrato que começou há meses vai para a equipe, como o executante' do
      stub_akad

      expect(cotar(adiantamento(inicio: '2026-09-01', fim: '2027-06-20'))).to start_with('O contrato começou em 01/09/2026')
    end

    it 'adiantamento: vai com o contrato, e o teto de 30% é nosso, porque a Akad não o confere', :aggregate_failures do
      pedidos = stub_akad(ordem: ordem)

      expect(cotar(adiantamento(valor_da_garantia: 72_001))).to eq(described_class::TEXTO_DO_TETO)
      expect(ordem).to be_empty

      cotar(adiantamento)
      corpo = nil
      expect(pedidos[:cotacao].with { |pedido| corpo = JSON.parse(pedido.body) }).to have_been_requested.once
      expect(corpo).to include('OperationCode' => 'PROTECTOR_ADIANTAMENTO_PAGAMENTO')
      expect(corpo['ContractData']).to include('Value' => 240_000.0, 'Identification' => 'Contrato 045/2026')
      expect(corpo['RiskAnalysis'].pluck('answer'))
        .to eq(['12000.0', '1', '2026-12-20T03:00:00.000Z', '2027-06-20T03:00:00.000Z'])
    end

    it 'licitação por menos de 90 dias sai com 90, e o agente fica sabendo' do
      stub_akad

      expect(cotar(licitacao(fim: '2027-01-20'))).to include('termina_em' => '20/03/2027', 'prazo_minimo_de_90_dias' => true)
    end

    it 'acima de 30% do documento: nada é chamado, e a equipe é avisada', :aggregate_failures do
      stub_akad(ordem: ordem)

      expect(cotar(licitacao(valor_do_documento: 30_000))).to eq(described_class::TEXTO_DO_TETO)
      expect(ordem).to be_empty
      expect(notas.sole).to include('R$ 12.000,00', AkadGarantia::EMPRESA)
    end

    it 'acima do que a empresa tem liberado: não cota, e o modelo não vê o limite', :aggregate_failures do
      stub_akad(ordem: ordem, empresas: empresa(grupo: { balance: 11_999.0 }))

      expect(cotar).to eq(described_class::TEXTO_DO_VALOR)
      expect(ordem).not_to include(:cotacao)
    end

    it 'a cotação em análise na Akad não leva o preço ao modelo', :aggregate_failures do
      stub_akad(cotacao: akad_fixture('cotacao').merge('moderationReasons' => ['limite']))

      expect(cotar).to eq(described_class::TEXTO_EM_ANALISE)
      expect(turno.cartoes).to be_empty
      expect(notas.sole).to include(AkadGarantia::MINUTA)

      cotar(judicial('civel'), entrega: novo_turno)
      expect(notas).to include(a_string_including('1ª Vara de Execuções Fiscais de São Paulo'))
    end

    it 'cada dado que falta ou não confere é pedido pelo nome, sem chamar nada', :aggregate_failures do
      stub_akad(ordem: ordem)

      expect(cotar({ 'modalidade' => 'outra' })).to include('modalidade')
      expect(cotar(licitacao(objeto: nil, fim: '2026-12-01', cnpj_da_empresa: '123'))).to include('cnpj_da_empresa, objeto, fim')
      expect(cotar(recursal(nome_de_quem_pede: '', cep_de_quem_pede: '123', anos: 7))).to include('anos, nome_de_quem_pede, cep_de_quem_pede')
      expect(ordem).to be_empty
    end

    it 'as fontes do CNPJ fora do ar: não cota e não inventa endereço', :aggregate_failures do
      pedidos = stub_akad
      stub_orgao(status: 500)

      expect(cotar).to eq(described_class::Falhas::TEXTO_INDISPONIVEL)
      expect(pedidos[:cotacao]).not_to have_been_requested
    end

    it 'o login recusado marca o acesso e avisa a equipe', :aggregate_failures do
      stub_akad
      stub_request(:post, "#{AkadGarantia::API}/security/connect/token").to_return(status: 400, body: { error: 'invalid_grant' }.to_json)

      expect(cotar).to eq(described_class::Falhas::TEXTO_PASSAR)
      expect(agente.acesso_da_seguradora.reload).to have_attributes(estado: 'recusado', motivo: 'acesso_recusado')
      expect(notas.sole).to include('Akad recusou o login')
    end

    it 'o login entra e a Akad não deixa cotar: a nota diz o que pedir a ela, e o acesso continua conferido', :aggregate_failures do
      stub_akad(cotacao: 403)

      expect(cotar).to eq(described_class::Falhas::TEXTO_PASSAR)
      expect(agente.acesso_da_seguradora.reload).to be_ok
      expect(notas.sole).to include('Peça à Akad para liberar')
    end
  end

  describe 'conferir a empresa' do
    it 'aprovada: pode cotar, e diz só se o valor cabe', :aggregate_failures do
      stub_akad(ordem: ordem)

      expect(conferir).to eq('situacao' => 'pode_cotar', 'empresa' => 'CONSTRUTORA EXEMPLO LTDA')
      expect(conferir(valor_da_garantia: 750_000)).to include('valor_cabe' => true)
      expect(conferir(valor_da_garantia: 750_001)).to include('valor_cabe' => false)
      expect(ordem).to eq(%i[login empresas])
    end

    it 'fora do cadastro ou com ele vencido: pede a análise', :aggregate_failures do
      stub_akad(ordem: ordem, empresas: empresa(expirationDate: '2026-01-01T00:00:00'))

      expect(conferir).to include('situacao' => 'pode_cotar')
      expect(ordem).to eq(%i[login empresas analise empresas])
    end

    it 'aprovada e ainda sem grupo econômico: em análise, e a próxima consulta pergunta de novo', :aggregate_failures do
      sem_grupo = akad_fixture('empresas').map { |item| item.merge('businessGroupFirmId' => nil) }
      stub_akad(empresas: sem_grupo)
      expect(conferir).to include('situacao' => 'em_analise')

      stub_akad
      expect(conferir).to include('situacao' => 'pode_cotar')
    end

    it 'recusada: a equipe sabe, o modelo não; o balanço só quando ele pode mudar a resposta', :aggregate_failures do
      stub_akad(empresas: empresa(status: 'DENIED'), analise: akad_fixture('analise_recusada'))
      expect(conferir).to eq('situacao' => 'precisa_da_equipe', 'empresa' => 'CONSTRUTORA EXEMPLO LTDA')

      Rails.cache.clear
      motivo = akad_fixture('analise_recusada')['deniedReasons'].first(1)
      stub_akad(empresas: empresa(status: 'DENIED'), analise: akad_fixture('analise_recusada').merge('deniedReasons' => motivo))
      expect(conferir['peca']).to eq(['o último balanço da empresa'])
      expect(notas.size).to eq(2)
    end

    it 'a quarta empresa da conversa vai para a equipe', :aggregate_failures do
      stub_akad
      %w[11444777000161 44556677000186 00000000000191].each { |cnpj| conferir(cnpj_da_empresa: cnpj) }

      expect(conferir).to eq(Autonomia::Agents::Tools::Native::ConferirEmpresaGarantia::TEXTO_DEMAIS)
      expect(conferir(cnpj_da_empresa: '11444777000161')).to include('situacao' => 'pode_cotar')
    end

    it 'o documento da empresa de teste só passa onde o ambiente o informa', :aggregate_failures do
      pedido = Autonomia::Agents::Tools::Native::SeguroGarantia::PedidoDeGarantia

      expect(pedido.documento_da_empresa('000.000.001-91')).to be_nil
      with_modified_env(AKAD_EMPRESA_DE_TESTE: '00000000191') { expect(pedido.documento_da_empresa('000.000.001-91')).to eq('00000000191') }
    end

    # #4015: na homologação, o documento de 11 dígitos da empresa de teste chega à Akad em vez de cair na recusa de CPF.
    it 'a empresa de teste com 11 dígitos é conferida na Akad onde o ambiente a informa', :aggregate_failures do
      stub_akad(ordem: ordem)

      with_modified_env(AKAD_EMPRESA_DE_TESTE: AkadGarantia::CPF) do
        expect(conferir(cnpj_da_empresa: AkadGarantia::CPF)).to include('situacao')
      end
      expect(ordem).to start_with(:login, :empresas)
    end
  end

  # O que faz duas cotações serem a mesma garantia é o que impede a segunda apólice.
  describe 'a identidade da garantia' do
    def chave(argumentos)
      seguro_garantia = Autonomia::Agents::Tools::Native::SeguroGarantia
      seguro_garantia::ChavesDaGarantia.da_garantia(seguro_garantia::PedidoDeGarantia.new(argumentos).identidade)
    end

    it 'a mesma com outro valor, outro prazo ou o número escrito de outro jeito' do
      iguais = [licitacao, licitacao(valor_da_garantia: 9_000, fim: '2027-09-20'), licitacao(numero_do_documento: '12/2026')]

      expect(iguais.map { |argumentos| chave(argumentos) }.uniq.size).to eq(1)
    end

    it 'a mesma quando o modelo manda a mais um campo de outra modalidade' do
      expect(chave(licitacao(recurso: 'ordinario', tribunal: 'TRT', anos: 5))).to eq(chave(licitacao))
    end

    # #4061: um processo tem uma garantia judicial. Cada diferença destas já deu a segunda apólice ao mesmo processo.
    it 'judicial: a mesma com outra modalidade, outra ação, outro CNPJ de quem recebe, a filial ou o número escrito de outro jeito' do
      iguais = [judicial('execucao_fiscal'), judicial('execucao_fiscal', acao: 'anulatoria'), judicial('fiscal_antecipatoria', acao: 'anulatoria'),
                judicial('civel'), judicial('trabalhista', documento_de_quem_pede: AkadGarantia::ORGAO),
                judicial('civel', cnpj_da_empresa: '12345678000276'),
                judicial('civel', numero_do_documento: 'Processo nº 50012345620264036100')]

      expect(iguais.map { |argumentos| chave(argumentos) }.uniq.size).to eq(1)
    end

    it 'judicial: outro processo ou outra empresa é outra garantia, e a do recurso trabalhista não é a do processo' do
      outras = [judicial('civel'), judicial('civel', numero_do_documento: '5001235-56.2026.4.03.6100'),
                judicial('civel', cnpj_da_empresa: AkadGarantia::ORGAO), recursal(numero_do_documento: '5001234-56.2026.4.03.6100')]

      expect(outras.map { |argumentos| chave(argumentos) }.uniq.size).to eq(4)
    end

    it 'outra com outro órgão, outro número, outra modalidade ou quando o cliente pede outra' do
      outras = [licitacao, licitacao(documento_de_quem_pede: '11444777000161'), licitacao(numero_do_documento: '13/2026'),
                licitacao(modalidade: 'executante', tipo_de_contrato: 'servico', cobertura_trabalhista: false), licitacao(outra_garantia: 'lote 2')]

      expect(outras.map { |argumentos| chave(argumentos) }.uniq.size).to eq(5)
    end

    it 'o mesmo lote escrito de outro jeito é a mesma garantia' do
      ['Lote 02', 'Lote nº 2', 'lote n. 2', 'LOTE N° 02', 'lote nº2'].each do |outro|
        expect(chave(licitacao(outra_garantia: outro))).to eq(chave(licitacao(outra_garantia: 'lote 2'))), outro
      end
    end

    it 'lotes com letra são garantias diferentes', :aggregate_failures do
      expect(['lote 1A', 'lote 1B', 'lote 1', 'lote A', 'lote B'].map { |lote| chave(licitacao(outra_garantia: lote)) }.uniq.size).to eq(5)
      diferentes = ['lote SP-01', 'lote RJ-01', 'ABC-01', 'XYZ-01', 'lote 1',
                    'Campinas/SP', 'Santos/SP', 'São Paulo a Curitiba', 'São Paulo a Santos', 'Lote A', 'Lote E']
      expect(diferentes.map { |lote| chave(licitacao(outra_garantia: lote)) }.uniq.size).to eq(11)
      [['SP-01', 'SP01', 'Lote SP 1'], ['UBS-01', 'UBS 01', 'lote UBS nº 1'], ['Campinas/SP', 'lote Campinas - SP'],
       ['Pintura e reforma', 'pintura/reforma'], ['Lote A', 'A'],
       ['lote 1 - pintura e reforma', 'lote 1 - pintura/reforma', 'lote 1 (entregue a Campinas)', 'lote 1']].each do |iguais|
        expect(iguais.map { |lote| chave(licitacao(outra_garantia: lote)) }.uniq.size).to eq(1)
      end
      expect(chave(licitacao(outra_garantia: 'Lote 1 A'))).to eq(chave(licitacao(outra_garantia: 'lote 1a')))
      expect(['Lote nº: 01', 'Lote nº - 1', 'lote n:1', 'Lote 1'].map { |lote| chave(licitacao(outra_garantia: lote)) }.uniq.size).to eq(1)
      expect(chave(licitacao(outra_garantia: 'Lote 1 N'))).to eq(chave(licitacao(outra_garantia: 'lote nº 1N')))
      expect(chave(licitacao(outra_garantia: 'Lote 1 N'))).not_to eq(chave(licitacao(outra_garantia: 'lote 1')))
    end

    it 'o lote vai escrito no objeto da apólice, uma vez só' do
      pedido = Autonomia::Agents::Tools::Native::SeguroGarantia::PedidoDeGarantia

      objetos = [{}, { outra_garantia: 'lote 2' }, { outra_garantia: 'lote 2', objeto: 'Lote 2: pintura' },
                 { outra_garantia: 'lote 1', objeto: 'Pintura do lote 10' }, { outra_garantia: 'A' }]
                .map { |troca| pedido.new(licitacao(**troca)).objeto }
      expect(objetos).to eq(['Reforma da escola', 'lote 2: Reforma da escola', 'Lote 2: pintura', 'lote 1: Pintura do lote 10',
                             'A: Reforma da escola'])
    end

    it 'a outra garantia do mesmo documento é reconhecida como irmã da primeira' do
      do_documento = Autonomia::Agents::Tools::Native::SeguroGarantia::ChavesDaGarantia.method(:do_documento)

      expect(do_documento.call(chave(licitacao(outra_garantia: 'lote 2')))).to eq(chave(licitacao))
    end
  end

  # #3991: o que as conversas reais com corretores ensinaram.
  describe 'o que parece garantia e não é, e o que vai para a equipe' do
    let(:troca) { format(Autonomia::Agents::Tools::Native::SeguroGarantia::Ferramenta::TEXTO_DA_TROCA, nome: 'MUNICIPIO DE VALE SERENO') }
    let(:contrato) { licitacao(modalidade: 'executante', tipo_de_contrato: 'servico', cobertura_trabalhista: false, fim: '2027-12-31') }

    it 'um CPF no lugar do CNPJ: aqui é só para empresa, sem ir à seguradora', :aggregate_failures do
      pedidos = stub_akad

      expect(conferir(cnpj_da_empresa: AkadGarantia::CPF)).to eq(Autonomia::Agents::Tools::Native::ConferirEmpresaGarantia::TEXTO_DO_CPF)
      expect(conferir(cnpj_da_empresa: '1')).to eq(Autonomia::Agents::Tools::Native::ConferirEmpresaGarantia::TEXTO_DO_CNPJ)
      expect(pedidos[:empresas]).not_to have_been_requested
    end

    it 'o CNPJ do órgão no lugar do da empresa: pede para conferir, e o órgão não é cadastrado na seguradora', :aggregate_failures do
      pedidos = stub_akad

      expect(conferir(cnpj_da_empresa: AkadGarantia::ORGAO)).to eq(troca)
      expect(cotar(licitacao(cnpj_da_empresa: AkadGarantia::ORGAO, documento_de_quem_pede: AkadGarantia::EMPRESA))).to eq(troca)
      expect(pedidos[:empresas]).not_to have_been_requested
      expect(pedidos[:analise]).not_to have_been_requested
      expect(pedidos[:cotacao]).not_to have_been_requested
    end

    it 'a estatal e a empresa privada seguem; sem resposta das fontes públicas, também', :aggregate_failures do
      stub_akad
      stub_orgao(codigo_natureza_juridica: 2038)
      expect(conferir(cnpj_da_empresa: AkadGarantia::ORGAO)).to include('situacao')

      Rails.cache.clear
      stub_orgao(status: 500)
      expect(conferir(cnpj_da_empresa: AkadGarantia::ORGAO)).to include('situacao')
      expect(conferir).to include('situacao' => 'pode_cotar')
    end

    it 'o contrato que começou há mais de dois meses não cota e vai para a equipe; o recente cota', :aggregate_failures do
      pedidos = stub_akad

      comecado = format(described_class::TEXTO_DO_COMECADO, inicio: '16/10/2026', inicio_iso: '2026-10-16')
      expect(cotar(contrato.merge('inicio' => '2026-10-16'))).to eq(comecado)
      expect(pedidos[:cotacao]).not_to have_been_requested
      expect(notas).to be_empty

      expect(cotar(contrato.merge('inicio' => '2026-10-17'), entrega: novo_turno)).to include('modalidade' => 'executante')
    end

    it 'na licitação, toda cotação avisa que ganhar pede outra garantia; no contrato, não', :aggregate_failures do
      stub_akad

      expect(cotar).to include('se_ganhar_pede_outra_garantia' => true)
      expect(cotar(contrato, entrega: novo_turno)).not_to have_key('se_ganhar_pede_outra_garantia')
    end
  end
end
