require 'rails_helper'

# #4085 — a quinta tentativa igual e sem avanço não chega à plataforma: volta para a pessoa com o próximo passo dela.
RSpec.describe Autonomia::Guide::Tentativas do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:operador) { Autonomia::Guide::Contexto.new(account: conta, user: conta_e_admin.last) }
  let(:agente) do
    Autonomia::Agents::Agent.create!(account: conta, name: 'Guia', agent_type: 'custom', status: :active, enabled: false,
                                     instruction: 'Guia.', config: { 'with_knowledge' => false })
  end

  def chamar(ferramenta, params)
    Autonomia::Agents::Tools::Native.const_get(ferramenta).new(agent: agente, params: params, operador: operador).call
  end

  def criar_etiqueta(titulo)
    chamar(:GuiaExecucao, 'acao' => 'POST labels', 'descricao' => 'Criar a etiqueta.', 'corpo_json' => { title: titulo }.to_json)
  end

  it 'na quinta recusa seguida, não chama a plataforma e pede o próximo passo da pessoa', :aggregate_failures do
    conta.labels.create!(title: 'vip')
    allow(operador.acoes).to receive(:executar).and_call_original

    quatro = Array.new(4) { criar_etiqueta('vip') }
    quinta = criar_etiqueta('vip')

    expect(quatro).to all(start_with('Não foi feito'))
    expect(quinta).to start_with('Pare').and include('PRÓXIMO PASSO', 'mostrar_tela', quatro.last.first(40))
    expect(criar_etiqueta('vip')).to eq(quinta)
    expect(operador.acoes).to have_received(:executar).exactly(4).times
  end

  it 'repetir com sucesso é trabalho: não conta, e o sucesso zera as recusas de antes', :aggregate_failures do
    conta.labels.create!(title: 'vip')
    3.times { criar_etiqueta('vip') }

    expect(Array.new(6) { |numero| criar_etiqueta("nova-#{numero}") }).to all(start_with('Feito.'))
    expect(Array.new(4) { criar_etiqueta('vip') }).to all(start_with('Não foi feito'))
  end

  it 'numa lista em que as primeiras já existem, a que falta é criada' do
    nomes = %w[vip ouro prata bronze]
    nomes.each { |nome| conta.labels.create!(title: nome) }

    expect([*nomes, 'nova'].map { |nome| criar_etiqueta(nome) }.last).to start_with('Feito.')
  end

  it 'outra ação tirou o impedimento: a que era recusada volta a ser tentada', :aggregate_failures do
    antiga = conta.labels.create!(title: 'vip')
    expect(Array.new(4) { criar_etiqueta('vip') }).to all(start_with('Não foi feito'))

    chamar(:GuiaLeitura, 'recurso' => 'labels')
    expect(criar_etiqueta('vip')).to start_with('Pare:')
    chamar(:GuiaExecucao, 'acao' => 'PATCH labels/:id', 'descricao' => 'Mudar.', 'caminho_json' => { id: antiga.id }.to_json,
                          'corpo_json' => { title: 'vip-antiga' }.to_json)

    expect(criar_etiqueta('vip')).to start_with('Feito.')
  end

  it 'a pessoa escreveu durante o trabalho: a tentativa barrada vale de novo', :aggregate_failures do
    pedido = Autonomia::Guide::Pedido.abrir(account: conta, user: conta_e_admin.last)
    trabalho = Autonomia::Guide::Contexto.new(account: conta, user: conta_e_admin.last, pedido_id: pedido)
    tentar = -> { trabalho.tentativas.tentar('executar_acao', 'POST labels', {}, { title: 'vip' }) { 'Não foi feito' } }
    4.times { tentar.call }
    expect(tentar.call).to start_with('Pare:')

    trabalho.mensagens_novas
    expect(tentar.call).to start_with('Pare:')
    allow(Autonomia::Guide::Pedido).to receive(:ler_juntas).with(pedido).and_return([{ 'texto' => 'já apaguei a antiga' }])
    trabalho.mensagens_novas

    expect(tentar.call).to eq('Não foi feito')
  end

  it 'a quinta resposta pronta de uma lista não é a primeira de novo' do
    tentativas = described_class.new
    respostas = %w[oi tchau preco prazo pix].map do |atalho|
      tentativas.tentar('executar_acao', 'POST canned_responses', {}, { short_code: atalho, content: 'x' }) { 'Não foi feito' }
    end

    expect(respostas).to all(eq('Não foi feito'))
  end

  it 'o registro apontado no corpo conta: a quinta caixa não é a primeira de novo', :aggregate_failures do
    tentativas = described_class.new
    por_na_caixa = lambda do |caixa, pessoas|
      tentativas.tentar('executar_acao', 'POST inbox_members', {}, { inbox_id: caixa, user_ids: pessoas }) { 'Não foi feito' }
    end

    expect((1..6).map { |caixa| por_na_caixa.call(caixa, [7]) }).to all(eq('Não foi feito'))
    expect([[8, 9], [9, 8], [8, 9], %w[9 8], [8, 9]].map { |pessoas| por_na_caixa.call(1, pessoas) }.last).to start_with('Pare:')
  end

  it 'outro registro ou outros campos é outra tentativa' do
    respostas = Array.new(6) do |numero|
      chamar(:GuiaExecucao, 'acao' => 'PATCH labels/:id', 'descricao' => 'Mudar.', 'caminho_json' => { id: numero + 900 }.to_json,
                            'corpo_json' => { title: 'x' }.to_json)
    end

    expect(respostas).to all(include('não veio de nenhuma'))
  end

  it 'leu o registro que faltava: a mesma mudança deixa de estar barrada', :aggregate_failures do
    etiqueta = conta.labels.create!(title: 'vip')
    mudar = lambda do
      chamar(:GuiaExecucao, 'acao' => 'PATCH labels/:id', 'descricao' => 'Mudar.', 'caminho_json' => { id: etiqueta.id }.to_json,
                            'corpo_json' => { title: 'ouro' }.to_json)
    end

    expect(Array.new(4) { mudar.call }).to all(include('não veio de nenhuma'))
    chamar(:GuiaLeitura, 'recurso' => 'labels')

    expect(mudar.call).not_to start_with('Pare:')
    expect(etiqueta.reload.title).to eq('ouro')
  end

  it 'o mesmo registro em número ou em texto é a mesma tentativa' do
    respostas = [900, 900, '900', 900, '900'].map do |id|
      chamar(:GuiaExecucao, 'acao' => 'PATCH labels/:id', 'descricao' => 'Mudar.', 'caminho_json' => { id: id }.to_json,
                            'corpo_json' => { title: 'x' }.to_json)
    end

    expect(respostas.last).to start_with('Pare:')
  end

  it 'trocar a ordem dos ids não lidos é a mesma tentativa' do
    respostas = [[12, 34], [34, 12], [12, 34], [34, 12], [12, 34]].map do |ids|
      chamar(:GuiaAcao, 'acao' => 'POST crm/cards/bulk', 'descricao' => 'Mover.', 'corpo_json' => { ids: ids }.to_json)
    end

    expect(respostas.last).to start_with('Pare:')
  end

  it 'a campanha incompleta que espera a vez de outra não avançou', :aggregate_failures do
    allow(operador.acoes).to receive(:descrever) do |_acao, dados|
      { frase: dados[:corpo][:title], conserto: { falta: 'Falta escolher quem vai receber.', rotulo: 'Dizer quem recebe' } }
    end
    propor = ->(titulo) { chamar(:GuiaAcao, 'acao' => 'POST campaigns', 'descricao' => 'Mandar.', 'corpo_json' => { title: titulo }.to_json) }

    expect(propor.call('Natal')).to include('Ainda não dá para confirmar')
    respostas = Array.new(5) { propor.call('Páscoa') }

    expect(respostas.first(4)).to all(start_with('Não preparei "Páscoa"'))
    expect(respostas.last).to start_with('Pare:').and include('logo depois daquela')
  end

  it 'vale também para a leitura que volta recusada e para a proposta', :aggregate_failures do
    leituras = Array.new(5) { chamar(:GuiaLeitura, 'recurso' => 'nao_existe') }
    propostas = Array.new(5) { chamar(:GuiaAcao, 'acao' => 'POST nao_existe', 'descricao' => 'Fazer.') }

    [leituras, propostas].each do |respostas|
      expect(respostas.first(4).join).not_to include('Pare:')
      expect(respostas.last).to start_with('Pare:')
    end
  end
end
