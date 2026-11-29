require 'rails_helper'

# #3273 (T12): a cotação do Seguro Auto Justos, do pedido ao cartão do PDF. Só WebMock e as fixtures anonimizadas
# (`JustosCotacaoAuto`); nenhum exemplo chama a Justos nem IA paga. As recusas estão em `cotar_seguro_auto_recusas_spec`.
RSpec.describe Autonomia::Agents::Tools::Native::CotarSeguroAuto do
  include JustosCotacaoAuto

  let(:account) { create(:account) }
  let(:conversa) { create(:conversation, account: account, inbox: create(:inbox, account: account), assignee: nil) }
  let(:agente) { agente_justos(account) }
  let(:delivery) { Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil) }
  let(:ordem) { [] }
  let(:entrega) { Autonomia::Agents::Tools::Native::SeguroAuto::EntregaDaCotacao }
  let(:quote_url) { "#{JustosCotacaoAuto::API}/brokers/quote" }
  let(:put_url) { "#{JustosCotacaoAuto::API}/brokers/quote/#{JustosCotacaoAuto::QUOTE_ID}/coverages" }

  around { |exemplo| no_ambiente_da_justos { exemplo.run } }

  before do
    enable_test_encryption!
    travel_to Time.utc(2026, 11, 29, 15, 0, 0)
  end

  def cotar(argumentos = pedido_completo_auto)
    described_class.new(agent: agente, params: argumentos, delivery: delivery).call
  end

  def corpo_da_cotacao
    corpo = nil
    expect(a_request(:post, quote_url).with { |requisicao| corpo = JSON.parse(requisicao.body) }).to have_been_made.once
    corpo
  end

  def selecao_gravada
    selecoes = []
    expect(a_request(:put, put_url).with { |requisicao| selecoes << JSON.parse(requisicao.body) }).to have_been_made.at_least_once
    selecoes.last
  end

  def pessoa_nascida_em(data)
    justos_fixture('pessoa_cpf').merge('birthday' => data)
  end

  it 'cliente que manda tudo: uma cotação, três preços, grava o Completo anual, PDF marcado como cartão antes (exemplo 1)' do
    stub_justos(ordem: ordem)

    saida = JSON.parse(cotar)

    cotacao = Autonomia::Agents::CotacaoDeAuto.sole
    expect(saida['planos'].pluck('plano')).to eq(%w[roubo_e_furto terceiros completo])
    expect(saida).to include('plano_do_pdf' => 'completo', 'pdf_vai_junto' => true, 'renovacao' => false,
                             'veiculo' => { 'marca_modelo' => 'Nissan - MARCH S 1.6 16V Flex Fuel 5p', 'ano_modelo' => 2013 })
    expect(cotacao.gravado).to include('chave' => 'completo', 'gravacao' => 1)
    expect(cotacao.pdf['blob_id']).to be_present
    expect(delivery.cartoes).to eq([entrega.cartao(cotacao)])
    expect(delivery.cartoes.first['posicao']).to eq('antes')
    expect(conversa.messages.count).to eq(0)
  end

  it 'ordem das chamadas: login, placa, CPF, quote, pricing×3, PUT annual e só então o PDF (R1, R7)' do
    stub_justos(ordem: ordem)

    cotar

    expect(ordem).to eq(%i[token login placa cpf quote pricing pricing pricing put pdf])
    expect(selecao_gravada).to include('policy_type' => 'annual')
  end

  it 'preço devolvido é o da simulação anual, não annual_price (R2)' do
    stub_justos

    completo = JSON.parse(cotar)['planos'].find { |plano| plano['plano'] == 'completo' }

    expect(completo).to include('preco_anual' => 'R$ 3.454,08', 'a_vista' => 'R$ 3.118,92')
    expect(completo.to_json).not_to include('3.631,32')
  end

  it 'corpo da cotação: FIPE e ano da consulta, birth_date aaaa-mm-dd e a comissão do acesso (R3, R5, aceite 11)' do
    stub_justos
    agente.acesso_da_seguradora.update!(comissao_percentual: 15)

    cotar

    expect(corpo_da_cotacao).to include(
      'plate' => 'ABC1D23', 'vehicle_fipe_code' => '023108-8', 'vehicle_model_year' => 2013, 'is_zero_km' => false,
      'vehicle_use' => 'personal', 'car_modifications' => false, 'vehicle_overnight_cep' => '30110000',
      'broker_commission_percentage' => 15, 'under_24' => false, 'is_insured' => false, 'previous_bonus' => '0',
      'insured' => { 'cpf_cnpj' => JustosCotacaoAuto::CPF, 'legal_name' => 'Joana Exemplo', 'social_name' => '',
                     'gender' => 'F', 'birth_date' => '1985-03-15', 'cep' => '30110000' }
    )
  end

  it 'retorno não contém nome, nascimento, sexo, CPF, placa, CEP nem comissão (R4, R5, aceite 13)' do
    stub_justos

    texto = cotar

    ['Joana', 'JOANA', '1985', JustosCotacaoAuto::CPF, JustosCotacaoAuto::PLACA, '30110000', 'commission', 'comiss'].each do |valor|
      expect(texto).not_to include(valor)
    end
    expect(Autonomia::Agents::CotacaoDeAuto.sole.attributes.except('dados_pessoais').to_json)
      .not_to include(JustosCotacaoAuto::CPF, 'Joana', JustosCotacaoAuto::PLACA)
  end

  it 'coberturas pedidas: 4º plano personalizado gravado e PDF dele; ajuste "300 mil → 250 mil" (exemplo 10)' do
    stub_justos(ordem: ordem)

    saida = JSON.parse(cotar(pedido_completo_auto(coberturas: { 'danos_materiais' => '300' })))

    expect(ordem.count(:pricing)).to eq(4)
    expect(saida['plano_do_pdf']).to eq('personalizado')
    expect(saida['ajustes']).to eq([{ 'cobertura' => 'danos_materiais', 'pedido' => '300', 'usado' => 'Danos materiais R$ 250 mil' }])
    expect(selecao_gravada['coverages_selected']).to include('danos-materiais' => 'material-250k', 'backup-car' => 'backup-car-7days')
  end

  describe 'condutor jovem (aceite 4, R-J6)' do
    it 'segurado de 22 anos: under_24 true no corpo e condutor_jovem_no_preco true' do
      stub_justos(pessoa: pessoa_nascida_em('10/05/2004'))

      expect(JSON.parse(cotar)['condutor_jovem_no_preco']).to be(true)
      expect(corpo_da_cotacao['under_24']).to be(true)
    end

    it '41 anos e ninguém contou: false' do
      stub_justos

      expect(JSON.parse(cotar)['condutor_jovem_no_preco']).to be(false)
    end

    it 'o cliente contou que alguém com menos de 24 dirige: true' do
      stub_justos

      cotar(pedido_completo_auto(alguem_menor_de_24_dirige: true))

      expect(corpo_da_cotacao['under_24']).to be(true)
    end

    it 'condutor principal com o nascimento DELE digitado: main_driver leva o dele e o under_24 sai da idade dele' do
      stub_justos
      stub_request(:get, "#{JustosCotacaoAuto::API}/brokers/user/personal-information/11144477735").to_return(status: 404)
      condutor = { 'cpf' => '11144477735', 'parentesco' => 'child', 'nome' => 'Filho Exemplo', 'data_nascimento' => '2006-05-01',
                   'sexo' => 'M' }

      cotar(pedido_completo_auto(condutor_principal: condutor))

      expect(corpo_da_cotacao).to include('under_24' => true, 'main_driver' => {
                                            'cpf' => '11144477735', 'legal_name' => 'Filho Exemplo', 'social_name' => '',
                                            'gender' => 'M', 'birth_date' => '2006-05-01', 'relationship' => 'child'
                                          })
      expect(corpo_da_cotacao['insured']['birth_date']).to eq('1985-03-15')
    end
  end

  describe 'renovação (aceite 14)' do
    it 'com seguradora e bônus: is_insured true, insurer_code e previous_bonus no corpo' do
      stub_justos

      saida = JSON.parse(cotar(pedido_completo_auto(ja_tem_seguro: true, classe_de_bonus: 5, seguradora_anterior_codigo: 5312)))

      expect(corpo_da_cotacao).to include('is_insured' => true, 'insurer_code' => 5312, 'previous_bonus' => '5')
      expect(saida['renovacao']).to be(true)
    end

    it 'ja_tem_seguro sem apólice: cota como novo com aviso' do
      stub_justos

      saida = JSON.parse(cotar(pedido_completo_auto(ja_tem_seguro: true)))

      expect(corpo_da_cotacao).to include('is_insured' => false, 'previous_bonus' => '0', 'insurer_code' => nil)
      expect(saida['aviso_renovacao']).to eq('cotado como seguro novo; com a apólice entra o bônus')
    end
  end

  it 'PDF 500: retorno com pdf_vai_junto false e planos, sem cartão (R7, aceite 9)' do
    stub_justos(pdf: 500)

    saida = JSON.parse(cotar)

    expect(saida['pdf_vai_junto']).to be(false)
    expect(saida['planos'].size).to eq(3)
    expect(delivery.cartoes).to be_empty
  end

  it 'peril sem rótulo: rastreado no log com peril e slug (contrato T9)' do
    cotacao = justos_fixture('cotacao_v2')
    cotacao['coverages_available']['peril-novo'] = { 'peril_options' => [{ 'slug' => 'opcao-nova' }] }
    cotacao['plans'].last['coverages_selected']['peril-novo'] = 'opcao-nova'
    stub_justos(cotacao: cotacao)
    allow(Rails.logger).to receive(:warn).and_call_original

    cotar

    expect(Rails.logger).to have_received(:warn).with(a_string_including('cobertura_sem_rotulo', 'peril=peril-novo slug=opcao-nova'))
  end

  describe 'o mesmo pedido de novo (R6, R-P23)' do
    before { stub_justos(ordem: ordem) }

    it 'o PDF já saiu: nenhuma chamada nova à Justos, nada gravado nem marcado, ja_enviado' do
      cotar
      cotacao = Autonomia::Agents::CotacaoDeAuto.sole
      entrega.new(conversation: conversa, cotacao: cotacao, sender_id: create(:agent_bot, account: account).id, atributos: {}).postar!
      ordem.clear
      outro_turno = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil)

      saida = JSON.parse(described_class.new(agent: agente, params: pedido_completo_auto, delivery: outro_turno).call)

      expect(ordem).to eq([])
      expect(saida).to include('ja_enviado' => true, 'pdf_vai_junto' => false)
      expect(outro_turno.cartoes).to be_empty
      expect(cotacao.reload.gravado['gravacao']).to eq(1)
    end

    it 'o PDF guardado não saiu: marca o cartão de novo, sem chamada nem PUT' do
      cotar
      ordem.clear

      saida = JSON.parse(cotar)

      expect(ordem).to eq([])
      expect(saida['pdf_vai_junto']).to be(true)
      expect(delivery.cartoes).to eq([entrega.cartao(Autonomia::Agents::CotacaoDeAuto.sole)])
    end

    it 'o PDF guardado foi varrido: grava de novo com PDF, sem nova cotação (requisito do T11 aprovado)' do
      cotar
      cotacao = Autonomia::Agents::CotacaoDeAuto.sole
      ActiveStorage::Blob.find(cotacao.pdf['blob_id']).purge
      ordem.clear

      saida = JSON.parse(cotar)

      expect(ordem).to eq(%i[put pdf])
      expect(saida['pdf_vai_junto']).to be(true)
      expect(cotacao.reload.gravado['gravacao']).to eq(2)
    end

    it 'repetição depois do PUT que falhou: grava e baixa o PDF sem nova cotação (R-P23)' do
      stub_request(:put, put_url).to_return(status: 500)
      expect(cotar).to eq(Autonomia::Agents::Tools::Native::SeguroAuto::FalhasDoAuto::TEXTO_INDISPONIVEL)
      stub_justos(ordem: ordem)
      ordem.clear

      saida = JSON.parse(cotar)

      expect(ordem).to eq(%i[put pdf])
      expect(saida).to include('plano_do_pdf' => 'completo', 'pdf_vai_junto' => true)
      expect(Autonomia::Agents::CotacaoDeAuto.count).to eq(1)
    end
  end

  describe 'manter_plano (R-C3, contrato T12 do ledger)' do
    let(:opcoes_anteriores) { Autonomia::Seguradoras::Justos::Recortes.cotacao(justos_fixture('cotacao_v2'))['opcoes'] }
    let(:selecao_do_ajuste) do
      justos_fixture('cotacao_v2')['plans'].last['coverages_selected'].merge('backup-car' => 'backup-car-30days')
    end

    def cotacao_anterior(planos, expira_em: 2.days.ago)
      Autonomia::Agents::CotacaoDeAuto.create!(account: account, conversation: conversa, agent: agente, quote_id: 'q-anterior',
                                               chave_do_pedido: 'pedido-anterior', opcoes: opcoes_anteriores, planos: planos,
                                               expira_em: expira_em)
    end

    before { stub_justos(ordem: ordem) }

    it 'ajuste_1 de cotação vencida, com dado novo: personalizado com a mesma selecao do ajuste_1, gravado com PDF' do
      cotacao_anterior([{ 'chave' => 'ajuste_1', 'nome' => 'Completo', 'selecao' => selecao_do_ajuste }])

      saida = JSON.parse(cotar(pedido_completo_auto(manter_plano: 'ajuste_1', alguem_menor_de_24_dirige: true)))

      nova = Autonomia::Agents::CotacaoDeAuto.order(:id).last
      expect(nova.plano('personalizado')['selecao']).to eq(selecao_do_ajuste)
      expect(selecao_gravada['coverages_selected']).to eq(selecao_do_ajuste)
      expect(saida).to include('plano_do_pdf' => 'personalizado', 'pdf_vai_junto' => true, 'ajustes' => [])
    end

    it 'plano pronto mantido (terceiros): grava o terceiros da cotação nova, nunca volta ao Completo' do
      cotacao_anterior([{ 'chave' => 'terceiros', 'nome' => 'Roubo e Furto + Terceiros', 'selecao' => {} }])

      saida = JSON.parse(cotar(pedido_completo_auto(manter_plano: 'terceiros')))

      expect(saida['plano_do_pdf']).to eq('terceiros')
      expect(saida['planos'].size).to eq(3)
    end

    it 'slug que sumiu nas opções novas: ajuste com usado nil e a cobertura fora da seleção' do
      cotacao_anterior([{ 'chave' => 'ajuste_1', 'nome' => 'Completo', 'selecao' => selecao_do_ajuste.merge('backup-car' => 'backup-car-60days') }])

      saida = JSON.parse(cotar(pedido_completo_auto(manter_plano: 'ajuste_1')))

      expect(saida['ajustes']).to eq([{ 'cobertura' => 'backup-car', 'pedido' => 'backup-car-60days', 'usado' => nil,
                                        'motivo' => 'não disponível para este carro' }])
      expect(selecao_gravada['coverages_selected']).not_to have_key('backup-car')
    end
  end

  describe 'a porta do contratado (R10)' do
    it 'agente comum com o slug gravado não recebe a ferramenta' do
      comum = Autonomia::Agents::Agent.create!(account: account, name: 'Comum', agent_type: 'custom', instruction: 'x',
                                               config: { 'native_tool_slugs' => ['cotar_seguro_auto'] })

      expect(described_class.available_for?(comum)).to be(false)
    end

    it 'contratado sem acesso conferido não recebe' do
      agente.acesso_da_seguradora.update!(estado: 'recusado')

      expect(described_class.available_for?(agente.reload)).to be(false)
    end
  end
end
