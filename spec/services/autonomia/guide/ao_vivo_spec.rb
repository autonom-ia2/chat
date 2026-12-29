require 'rails_helper'

# O que a pessoa vê enquanto o Guia trabalha (#4083).
RSpec.describe Autonomia::Guide::AoVivo do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:pedido) { Autonomia::Guide::Pedido.abrir(account: conta, user: admin) }
  let(:registro) { Autonomia::Guide::Registro.new }
  let(:ao_vivo) { described_class.new(pedido_id: pedido, account: conta, user: admin, registro: registro) }
  let(:avisos) { [] }

  before do
    pedido
    allow(ActionCable.server).to receive(:broadcast) { |canal, corpo| avisos << [canal, corpo] }
  end

  def dados = avisos.map { |_canal, corpo| corpo[:data].except('account_id', 'pedido_id') }

  def escrever(*pedacos)
    stub_const("#{described_class}::LOTE", 0)
    pedacos.each { |pedaco| ao_vivo.texto(pedaco) }
  end

  def na_busca = Autonomia::Guide::Pedido.ler(pedido, account: conta, user: admin)

  it 'sai só no canal da pessoa que perguntou, com a conta e o pedido', :aggregate_failures do
    ao_vivo.nova_rodada

    canal, corpo = avisos.first
    expect(canal).to eq(admin.pubsub_token)
    expect(corpo).to eq(event: 'guide.pedido.andamento', data: { 'account_id' => conta.id, 'pedido_id' => pedido, 'rodada' => 1 })
  end

  it 'manda cada pedaço com a posição dele, contada como o JavaScript conta' do
    ao_vivo.nova_rodada
    escrever('{"reply":"Oi 🎉', ' tudo', ' bem"')

    expect(dados.drop(1)).to eq([{ 'rodada' => 1, 'de' => 0, 'texto' => 'Oi 🎉' }, { 'rodada' => 1, 'de' => 5, 'texto' => ' tudo' },
                                 { 'rodada' => 1, 'de' => 10, 'texto' => ' bem' }])
  end

  it 'junta os pedaços miúdos num envio só, e o fim do texto sai na hora' do
    stub_const("#{described_class}::LOTE", 60)
    ao_vivo.nova_rodada
    ['{"reply":"a', 'b', 'c', 'd"'].each { |pedaco| ao_vivo.texto(pedaco) }

    expect(dados.filter_map { |item| item['texto'] }).to eq(%w[a bcd])
  end

  it 'diz que está juntando as informações depois de usar uma ferramenta, e só então' do
    ao_vivo.nova_rodada
    ao_vivo.ferramenta('ler_da_conta')
    ao_vivo.etapa('ler_da_conta', sobre: 'conversations')
    ao_vivo.nova_rodada
    ao_vivo.nova_rodada

    expect(dados).to eq([{ 'rodada' => 1 }, { 'rodada' => 1, 'etapa' => 'ler_da_conta' },
                         { 'rodada' => 1, 'etapa' => 'ler_da_conta', 'sobre' => 'conversations' },
                         { 'rodada' => 2, 'etapa' => 'juntando' }, { 'rodada' => 3 }])
  end

  # #4082 — a pessoa espera segundos até a resposta: o que ele diz antes de consultar aparece na hora, no lugar do passo.
  it 'o que o modelo diz antes de usar uma ferramenta sai inteiro, como fala, e segue com o passo', :aggregate_failures do
    ao_vivo.nova_rodada
    ao_vivo.nova_mensagem(comentario: true)
    escrever('{"reply":"Vou olhar ', 'as vendas."', ',"confidence":1}')
    ao_vivo.etapa('ler_da_conta', sobre: 'crm/cards')

    expect(dados.drop(1)).to eq([{ 'rodada' => 1, 'fala' => 'Vou olhar as vendas.' },
                                 { 'rodada' => 1, 'etapa' => 'ler_da_conta', 'sobre' => 'crm/cards', 'fala' => 'Vou olhar as vendas.' }])
    expect(na_busca['andamento']).to include('fala' => 'Vou olhar as vendas.', 'etapa' => 'ler_da_conta')
    expect(registro.diagnostico['tempos']).to include('primeira_fala_ms')
    expect(registro.diagnostico['tempos']).not_to have_key('primeira_palavra_ms')
  end

  it 'a frase aparece enquanto o modelo ainda escreve o resto do pedido', :aggregate_failures do
    ao_vivo.nova_rodada
    ao_vivo.ferramenta('executar_acao')
    ao_vivo.argumentos('{"fala":"Vou criar ')
    expect(dados.pluck('fala').compact).to be_empty
    ao_vivo.argumentos('a etiqueta \\"VIP\\".","corpo_json":"{')
    ao_vivo.ferramenta('executar_acao')
    ao_vivo.argumentos('{"fala":"","corpo_json":""}')

    expect(dados.pluck('fala').compact.uniq).to eq(['Vou criar a etiqueta "VIP".'])
  end

  it 'a frase que vem com a ferramenta sai na hora, uma por ida ao modelo', :aggregate_failures do
    ao_vivo.nova_rodada
    ao_vivo.dizer('Vou olhar as vendas.')
    ao_vivo.dizer('Vou olhar as conversas.')
    ao_vivo.dizer(nil)
    ao_vivo.nova_rodada
    ao_vivo.dizer('Agora, os motivos.')

    expect(dados.pluck('fala').compact).to eq(['Vou olhar as vendas.', 'Agora, os motivos.'])
    expect(na_busca['andamento']).to include('fala' => 'Agora, os motivos.')
    expect(registro.diagnostico['tempos']).to include('primeira_fala_ms')
  end

  it 'depois da fala, a resposta começa do zero' do
    ao_vivo.nova_rodada
    ao_vivo.nova_mensagem(comentario: true)
    escrever('{"reply":"Vou olhar."}')
    ao_vivo.nova_mensagem
    escrever('{"reply":"São 12."')

    expect(dados.last).to eq('rodada' => 1, 'de' => 0, 'texto' => 'São 12.')
  end

  it 'quem está sem o cabo acha a etapa e o texto na busca, só enquanto o Guia trabalha', :aggregate_failures do
    ao_vivo.nova_rodada
    ao_vivo.etapa('ler_da_conta', sobre: 'contacts')
    expect(na_busca).to include('etapa' => 'ler_da_conta', 'andamento' => { 'rodada' => 1, 'etapa' => 'ler_da_conta', 'sobre' => 'contacts' })

    escrever('{"reply":"Você tem', ' 48."')
    expect(na_busca['andamento']).to eq('rodada' => 1, 'texto' => 'Você tem 48.')

    Autonomia::Guide::Pedido.concluir(pedido, { text: 'Você tem 48.' })
    expect(na_busca).not_to have_key('andamento')
  end

  # #4082 — num trabalho longo, quem fecha o painel e volta vê o que ele está fazendo e o que já ficou pronto.
  it 'mostra os últimos feitos e quantos são, e a busca os traz junto do passo de agora', :aggregate_failures do
    ao_vivo.nova_rodada
    ao_vivo.etapa('executar_acao')
    ao_vivo.feitos(%w[um dois três quatro])
    feitos = { 'total' => 4, 'ultimos' => %w[quatro três dois] }

    expect(dados.last).to eq('rodada' => 1, 'feitos' => feitos)
    expect(na_busca['andamento']).to eq('rodada' => 1, 'etapa' => 'executar_acao', 'feitos' => feitos)

    ao_vivo.nova_rodada
    ao_vivo.etapa('ler_da_conta', sobre: 'inboxes')
    expect(na_busca['andamento']).to include('sobre' => 'inboxes', 'feitos' => feitos)
  end

  it 'o fim do pedido avisa a tela para buscar, na falha também', :aggregate_failures do
    Autonomia::Guide::Pedido.falhar(pedido)

    expect(avisos.last.first).to eq(admin.pubsub_token)
    expect(dados).to eq([{ 'fim' => true }])
  end

  it 'o aviso de fim que falha não desfaz o pedido pronto' do
    allow(User).to receive(:where).with(id: admin.id).and_raise(ActiveRecord::ConnectionNotEstablished)

    expect { described_class.avisar_fim(pedido, { 'user_id' => admin.id, 'account_id' => conta.id }) }.not_to raise_error
  end

  it 'mede a primeira etapa e a primeira palavra, uma vez', :aggregate_failures do
    ao_vivo.nova_rodada
    ao_vivo.etapa('ler_da_conta')
    escrever('{"reply":"Oi')
    antes = registro.diagnostico['tempos'].slice('primeira_etapa_ms', 'primeira_palavra_ms')
    sleep(0.01)
    escrever(' tudo')
    ao_vivo.etapa('ler_da_central')

    expect(antes.size).to eq(2)
    expect(registro.diagnostico['tempos']).to include(antes)
  end

  it 'o cabo fora do ar não derruba a resposta, mas o relógio da ida ao modelo passa', :aggregate_failures do
    allow(ActionCable.server).to receive(:broadcast).and_raise(Redis::CannotConnectError)
    expect { ao_vivo.nova_rodada }.not_to raise_error

    allow(ActionCable.server).to receive(:broadcast).and_raise(Crm::Ai::ResponsesClient::AttemptTimeout)
    expect { ao_vivo.nova_rodada }.to raise_error(Crm::Ai::ResponsesClient::AttemptTimeout)
  end
end
