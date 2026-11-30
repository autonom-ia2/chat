require 'rails_helper'

# #3273 (T12): as recusas da cotação do Seguro Auto Justos. Cada uma registra o código literal (os gatilhos do registro
# estão no `recusa_registro_spec`); aqui, o que o modelo recebe, a nota da equipe e o que NÃO foi chamado na Justos.
RSpec.describe Autonomia::Agents::Tools::Native::CotarSeguroAuto do
  include JustosCotacaoAuto

  let(:account) { create(:account) }
  let(:conversa) { create(:conversation, account: account, inbox: create(:inbox, account: account), assignee: nil) }
  let(:agente) { agente_justos(account) }
  let(:delivery) { Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil) }
  let(:ordem) { [] }
  let(:recusa) { Autonomia::Agents::Tools::Recusa }

  around { |exemplo| no_ambiente_da_justos { exemplo.run } }

  before do
    enable_test_encryption!
    travel_to Time.utc(2026, 11, 29, 15, 0, 0)
    allow(recusa).to receive(:registrar).and_call_original
  end

  def cotar(argumentos, entrega: delivery)
    described_class.new(agent: agente, params: argumentos, delivery: entrega).call
  end

  def notas
    conversa.messages.where(private: true).pluck(:content)
  end

  def veiculo_com(**troca)
    justos_fixture('veiculo_placa').merge(troca.transform_keys(&:to_s))
  end

  # A suíte roda em `en`: a nota compara com o catálogo, nunca com o texto em pt-BR.
  def nota_do_perfil(motivo)
    I18n.t('autonomia.contratados.justos.notas.fora_do_perfil', motivo: I18n.t("autonomia.contratados.justos.perfil.#{motivo}"))
  end

  def registrou(codigo, faltando: anything)
    expect(recusa).to have_received(:registrar).with(codigo, hash_including(slug: 'cotar_seguro_auto', faltando: faltando))
  end

  it 'sem conversa: cotacao_auto_sem_conversa, sem chamar a Justos' do
    stub_justos(ordem: ordem)

    expect(JSON.parse(cotar(pedido_completo_auto, entrega: nil))).to include('error' => 'cotacao_auto_sem_conversa')
    expect(ordem).to eq([])
  end

  describe 'fora do perfil (R-P24, exemplo 6)' do
    before { stub_justos(ordem: ordem) }

    it 'aplicativo com CPF, CEP e ja_tem_seguro null: recusa fora_do_perfil com nota, sem chamar a Justos' do
      saida = JSON.parse(cotar({ 'placa' => nil, 'cpf' => nil, 'cep_pernoite' => nil, 'ja_tem_seguro' => nil,
                                 'fora_do_perfil' => 'aplicativo' }))

      expect(saida['instrucao']).to include('fora do perfil da Justos')
      expect(notas).to eq([nota_do_perfil('aplicativo')])
      expect(ordem).to eq([])
      registrou('fora_do_perfil')
    end

    it 'carro modificado: fora_do_perfil com a nota da modificação, sem chamar a Justos' do
      cotar(pedido_completo_auto(modificado: true))

      expect(notas).to eq([nota_do_perfil('modificado')])
      expect(ordem).to eq([])
    end

    it 'fora_do_perfil fora do enum: dados_da_cotacao_auto com faltando fora_do_perfil, sem nota e sem Justos' do
      saida = JSON.parse(cotar(pedido_completo_auto(fora_do_perfil: 'caminhao')))

      expect(saida['faltando']).to eq(%w[fora_do_perfil])
      expect(notas).to be_empty
      expect(ordem).to eq([])
      registrou('dados_da_cotacao_auto', faltando: %w[fora_do_perfil])
    end

    it 'FIPE 260 mil: fora_do_perfil com nota, sem cotar (R3)' do
      fipe = [{ 'fipe_code' => '000000-1', 'description' => 'Carro Caro', 'fipe_price' => 260_000 }]
      stub_justos(ordem: ordem, veiculo: veiculo_com(fipes_info: fipe))

      cotar(pedido_completo_auto)

      expect(notas).to eq([nota_do_perfil('fipe')])
      expect(ordem).not_to include(:quote)
      registrou('fora_do_perfil')
    end
  end

  describe 'o que falta (R-P25, exemplos 3 e 4; T16 correção 1)' do
    before { stub_justos(ordem: ordem) }

    it 'só placa: dados_da_cotacao_auto com faltando cpf, cep e ja_tem_seguro e o carro achado' do
      saida = JSON.parse(cotar({ 'placa' => JustosCotacaoAuto::PLACA, 'cpf' => nil, 'cep_pernoite' => nil, 'ja_tem_seguro' => nil }))

      expect(saida['faltando']).to eq(%w[cpf cep_pernoite ja_tem_seguro])
      expect(saida['veiculo']).to eq('marca_modelo' => 'Nissan - MARCH S 1.6 16V Flex Fuel 5p', 'ano_modelo' => 2013)
      expect(ordem).to eq(%i[token login placa])
      registrou('dados_da_cotacao_auto', faltando: %w[cpf cep_pernoite ja_tem_seguro])
    end

    it 'sem placa nem chassi: recusa logo, sem chamar a Justos' do
      saida = JSON.parse(cotar(pedido_completo_auto(placa: nil)))

      expect(saida['faltando']).to eq(%w[placa])
      expect(ordem).to eq([])
    end

    it 'placa fora da forma: dados_da_cotacao_auto com faltando placa, sem chamar a Justos (T12 correção 2)' do
      saida = JSON.parse(cotar(pedido_completo_auto(placa: 'ABC12')))

      expect(saida['faltando']).to eq(%w[placa])
      expect(ordem).to eq([])
      registrou('dados_da_cotacao_auto', faltando: %w[placa])
    end

    it 'cpf nil: dados_da_cotacao_auto com faltando cpf, sem consultar CPF nem cotar' do
      saida = JSON.parse(cotar(pedido_completo_auto(cpf: nil)))

      expect(saida['faltando']).to eq(%w[cpf])
      expect(ordem).not_to include(:cpf, :quote)
    end

    it 'CPF com um dígito trocado: falta o CPF, sem consultar a Justos pelo CPF (T10 correção 2)' do
      saida = JSON.parse(cotar(pedido_completo_auto(cpf: '12345678908')))

      expect(saida['faltando']).to eq(%w[cpf])
      expect(ordem).not_to include(:cpf, :quote)
      registrou('dados_da_cotacao_auto', faltando: %w[cpf])
    end

    it 'CPF não achado (404): dados_do_segurado com nome, nascimento e sexo, sem recusa de placa (R-P17)' do
      stub_request(:get, "#{JustosCotacaoAuto::API}/brokers/user/personal-information/#{JustosCotacaoAuto::CPF}")
        .to_return(status: 404)

      saida = JSON.parse(cotar(pedido_completo_auto))

      expect(saida['faltando']).to eq(%w[nome data_nascimento sexo])
      registrou('dados_do_segurado', faltando: %w[nome data_nascimento sexo])
    end

    it 'condutor não achado: dados_do_segurado com os campos DO CONDUTOR, nunca os do segurado' do
      stub_request(:get, "#{JustosCotacaoAuto::API}/brokers/user/personal-information/11144477735").to_return(status: 404)

      saida = JSON.parse(cotar(pedido_completo_auto(condutor_principal: { 'cpf' => '11144477735', 'parentesco' => 'spouse' })))

      expect(saida['faltando']).to eq(%w[condutor_principal.nome condutor_principal.data_nascimento condutor_principal.sexo])
      expect(ordem).not_to include(:quote)
    end
  end

  describe 'o carro' do
    it 'duas versões FIPE: recusa versao_fipe com a lista, sem cotar' do
      versoes = [{ 'fipe_code' => '1', 'description' => 'Versão A', 'fipe_price' => 50_000 },
                 { 'fipe_code' => '2', 'description' => 'Versão B', 'fipe_price' => 60_000 }]
      stub_justos(ordem: ordem, veiculo: veiculo_com(fipes_info: versoes))

      saida = JSON.parse(cotar(pedido_completo_auto))

      expect(saida['versoes']).to eq([{ 'indice' => 1, 'descricao' => 'Versão A' }, { 'indice' => 2, 'descricao' => 'Versão B' }])
      expect(ordem).not_to include(:quote)
      registrou('versao_fipe', faltando: %w[versao_fipe])
    end

    it 'placa não achada: veiculo_nao_encontrado' do
      stub_justos(ordem: ordem)
      stub_request(:get, "#{JustosCotacaoAuto::API}/brokers/vehicle/plate/#{JustosCotacaoAuto::PLACA}").to_return(status: 404)

      expect(JSON.parse(cotar(pedido_completo_auto))['faltando']).to eq(%w[placa])
      registrou('veiculo_nao_encontrado', faltando: %w[placa])
    end

    it 'sem versão FIPE com preço: veiculo_sem_fipe, sem nota (passar para a equipe)' do
      stub_justos(ordem: ordem, veiculo: veiculo_com(fipes_info: []))

      saida = JSON.parse(cotar(pedido_completo_auto))

      expect(saida['instrucao']).to include('Passe a conversa para a equipe')
      expect(notas).to be_empty
      registrou('veiculo_sem_fipe')
    end
  end

  it 'seguradora inválida: recusa seguradora_anterior com a lista, sem cotar' do
    stub_justos(ordem: ordem)

    saida = JSON.parse(cotar(pedido_completo_auto(ja_tem_seguro: true, classe_de_bonus: 3, seguradora_anterior_codigo: seguradora_ausente)))

    expect(saida['seguradoras']).to include({ 'codigo' => 5312, 'nome' => 'Bradesco Seguros' })
    expect(ordem).not_to include(:quote)
    registrou('seguradora_anterior', faltando: %w[seguradora_anterior_codigo])
  end

  # #3289 (C10): o retorno da recusa não passa para o turno seguinte; a lista volta no contexto até sair a cotação.
  it 'seguradora inválida: a lista fica no contexto dos próximos turnos e sai com a cotação da renovação', :aggregate_failures do
    stub_justos(ordem: ordem)
    no_turno = Autonomia::Agents::Tools::Native::SeguroAuto::CotacaoNoTurno

    cotar(pedido_completo_auto(ja_tem_seguro: true, classe_de_bonus: 3, seguradora_anterior_codigo: seguradora_ausente))
    pendente = no_turno.texto(conversation: conversa, agent: agente)
    cotar(pedido_completo_auto(ja_tem_seguro: true, classe_de_bonus: 3, seguradora_anterior_codigo: 5312))
    depois = no_turno.texto(conversation: conversa, agent: agente)

    expect(pendente).to include('`seguradora_anterior_codigo`', '{"codigo":5312,"nome":"Bradesco Seguros"}')
    expect(depois).to start_with(no_turno::CABECALHO)
    expect(depois).not_to include('Bradesco Seguros')
  end

  it 'manter_plano inexistente: plano_auto_inexistente com as chaves, sem chamar a Justos' do
    stub_justos(ordem: ordem)

    saida = JSON.parse(cotar(pedido_completo_auto(manter_plano: 'ajuste_9')))

    expect(saida['planos']).to eq([])
    expect(ordem).to eq([])
    registrou('plano_auto_inexistente', faltando: %w[manter_plano])
  end

  it 'acesso recusado: nota, acesso marcado e texto de passar (R10)' do
    stub_justos
    stub_request(:post, "#{JustosCotacaoAuto::API}/brokers/auth/api-token").to_return(status: 401)

    texto = cotar(pedido_completo_auto)

    expect(texto).to eq(Autonomia::Agents::Tools::Native::SeguroAuto::FalhasDoAuto::TEXTO_PASSAR)
    expect(agente.acesso_da_seguradora.reload.estado).to eq('recusado')
    expect(notas.size).to eq(1)
  end

  it 'turno superado: não cota' do
    stub_justos(ordem: ordem)
    Autonomia::Agents::Fase2.ligar!(account)
    conversa.update!(additional_attributes: { Autonomia::Agents::Operate::ReplyJob::DEBOUNCE_KEY => { 'pending_message_id' => 78 } })
    turno = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil, origin_message_id: 77)

    expect(cotar(pedido_completo_auto, entrega: turno)).to eq(described_class::TURNO_SUPERADO)
    expect(ordem).to eq([])
    expect(Autonomia::Agents::CotacaoDeAuto.count).to eq(0)
  end

  it 'cotação 422 da Justos: a mensagem volta marcada como dado externo, sem nota (R-P26, exemplo 9)' do
    stub_justos
    stub_request(:post, "#{JustosCotacaoAuto::API}/brokers/quote")
      .to_return(status: 422, body: { 'message' => 'CEP de pernoite inválido' }.to_json)

    texto = cotar(pedido_completo_auto)

    expect(texto).to include(recusa::AVISO_DE_DADO_EXTERNO, 'CEP de pernoite inválido')
    expect(notas).to be_empty
    expect(Autonomia::Agents::CotacaoDeAuto.count).to eq(0)
  end
end
