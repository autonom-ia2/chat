require 'rails_helper'

# #3759 — o que a ferramenta marca para sair por escrito (o PDF da cotação) sai durante a ligação, e a voz só diz que
# mandou o que saiu. Na ligação de teste de 12/12/2026 a agente disse "te mandei o comparativo" e nada saiu.
RSpec.describe Autonomia::Agents::Voz::CartoesNaLigacao do
  let(:account) { conta_da_fase2 }
  let(:inbox) do
    create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true }).inbox
  end
  let(:conversation) { create(:conversation, inbox: inbox, account: account, assignee: nil) }
  let(:agent) do
    marca = { 'modelo' => 'seguro_viagem_universal', 'nome_agente' => 'Bia', 'nome_corretora' => 'Corretora Exemplo' }
    criar_principal(account, name: 'Bia', config: { 'contratado' => marca })
  end
  let(:robo) { create(:agent_bot, account: account) }
  let(:call) do
    create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C3759',
                  status: 'in_progress', meta: { 'agente_ia' => agent.id })
  end
  let(:cotacao) do
    Autonomia::Agents::CotacaoDeViagem.create!(
      account: account, conversation: conversation, agent: agent, id_cotacao: 'c-1',
      planos: [{ 'codigo' => 'P1', 'nome' => 'Especial UA 100K BRL', 'preco_total' => '360.0', 'max_parcelas' => 12,
                 'idade_minima' => 0, 'idade_maxima' => 65,
                 'faixas' => [{ 'de' => 0, 'ate' => 65, 'valor' => '120.0', 'valor_moeda' => '120.0' }],
                 'coberturas' => [{ 'id_beneficio' => 2898, 'nome' => 'Despesas Médicas', 'valor' => 'R$ 100.000', 'moeda' => 'BRL' }] }],
      pedido: { 'destinos' => ['BR'], 'data_saida' => '2027-02-02', 'data_retorno' => '2027-02-06', 'idades' => [47],
                'motivo' => nil, 'universal' => {} }
    )
  end
  let(:comparativo) { Autonomia::Agents::Tools::Native::SeguroViagem::EntregaDoComparativo }
  let(:ferramentas) { Autonomia::Agents::Voz::Ferramentas.new(agent: agent, conversation: conversation, call: call) }
  let(:cotar) { instance_double(Autonomia::Agents::Tools::Bound) }
  let(:marca_da_ligacao) { Autonomia::Agents::Voz::Ferramentas::MARCA_DO_ENVIO }

  around { |exemplo| with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true') { exemplo.run } }

  before do
    enable_test_encryption!
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: robo)
    # Como a `cotar_seguro_viagem`: marca o comparativo no turno e diz ao modelo que o PDF vai junto da resposta.
    allow(cotar).to receive(:execute) do |_argumentos, delivery:|
      delivery.trocar_cartao(comparativo.cartao(cotacao))
      JSON.generate(planos: [{ codigo: 'P1' }], pdf_vai_junto: true)
    end
    allow(ferramentas).to receive(:do_dono).and_return('cotar_seguro_viagem' => cotar)
  end

  def cotar_na_ligacao = JSON.parse(ferramentas.executar('cotar_seguro_viagem', '{}', call_id: 'f1').first)
  def publicas = conversation.messages.reload.where(private: false, message_type: :outgoing)

  it 'o PDF sai na conversa logo depois da ferramenta, marcado com a ligação, e a saída diz que saiu', :aggregate_failures do
    saida = cotar_na_ligacao

    expect(saida).to include('planos' => [{ 'codigo' => 'P1' }])
    expect(saida).not_to have_key('pdf_vai_junto')
    expect(saida).not_to have_key('nao_enviado')
    expect(saida['enviado_na_ligacao']).to include('o comparativo dos planos em PDF')
    pdf = publicas.sole
    expect(pdf.sender).to eq(robo)
    expect(pdf.attachments.size).to eq(1)
    expect(pdf.content_attributes).to include(marca_da_ligacao => call.id, comparativo::CHAVE => cotacao.id,
                                              'autonomia_agent_id' => agent.id)
  end

  it 'a Ponte acompanha a entrega dele (✓✓, "não saiu") como a de tudo que a voz manda por escrito' do
    cotar_na_ligacao
    publicas.sole.update!(status: :failed)

    novidade = Autonomia::Agents::Voz::EntregaNaLigacao.new(call).novidades.sole
    expect(novidade.falar).to be(true)
  end

  it 'o mesmo cartão não sai duas vezes na ligação, e a ferramenta que o marca de novo diz o que aconteceu', :aggregate_failures do
    cotar_na_ligacao
    de_novo = cotar_na_ligacao

    expect(publicas.count).to eq(1)
    expect(de_novo).not_to have_key('pdf_vai_junto')
    expect(de_novo['enviado_na_ligacao']).to include('o comparativo dos planos em PDF')
  end

  it 'a ferramenta que marca de novo o mesmo cartão (marcar_cartao) não promete que o PDF vai junto' do
    cotar_na_ligacao
    allow(cotar).to receive(:execute).and_return('{"planos":[],"pdf_vai_junto":true}')

    expect(JSON.parse(ferramentas.executar('cotar_seguro_viagem', '{}', call_id: 'f2').first)).to eq('planos' => [])
  end

  it 'a ferramenta que não marca nada sai como veio' do
    cotar_na_ligacao
    allow(cotar).to receive(:execute).and_return('{"ok":true}')

    expect(ferramentas.executar('cotar_seguro_viagem', '{}', call_id: 'f2').first).to eq('{"ok":true}')
  end

  context 'when o PDF não sai (caminho triste)' do
    it 'erro ao postar: nada na conversa, e a saída manda a voz não dizer que mandou', :aggregate_failures do
      allow_any_instance_of(comparativo).to receive(:postar!).and_raise(ActiveRecord::RecordInvalid) # rubocop:disable RSpec/AnyInstance

      saida = cotar_na_ligacao

      expect(publicas).to be_empty
      expect(saida).not_to have_key('pdf_vai_junto')
      expect(saida).not_to have_key('enviado_na_ligacao')
      expect(saida['nao_enviado']).to include('o comparativo dos planos em PDF', 'Não diga que mandou')
    end

    it 'com responsável na conversa, o PDF vira nota da equipe e não chega ao cliente: conta como não enviado' do
      conversation.update!(assignee: create(:user, account: account))

      saida = cotar_na_ligacao

      expect(publicas).to be_empty
      expect(saida['nao_enviado']).to include('o comparativo dos planos em PDF')
    end

    it 'sem o robô da agente na caixa, nada sai e a saída diz isso' do
      Autonomia::Agents::AgentInbox.where(agent: agent).delete_all

      expect(cotar_na_ligacao['nao_enviado']).to include('o comparativo dos planos em PDF')
      expect(publicas).to be_empty
    end
  end

  it 'fora de uma ligação, nada sai por aqui e a saída fica como veio' do
    sem_ligacao = Autonomia::Agents::Voz::Ferramentas.new(agent: agent, conversation: conversation)
    allow(sem_ligacao).to receive(:do_dono).and_return('cotar_seguro_viagem' => cotar)

    saida = JSON.parse(sem_ligacao.executar('cotar_seguro_viagem', '{}', call_id: 'f1').first)

    expect(saida).to include('pdf_vai_junto' => true)
    expect(publicas).to be_empty
  end

  # #3848 — o cliente corrigiu um dado enquanto o backend do GPT-Live cotava: a agente delegou de novo e a primeira
  # cotação, com o dado errado, termina com a segunda na fila.
  describe 'com outro pedido da agente na fila do backend' do
    let(:corrigida) do
      cotacao.dup.tap do |nova|
        nova.id_cotacao = 'c-2'
        nova.pedido = cotacao.pedido.merge('idades' => [46], 'corrige_a_anterior' => true)
        nova.save!
      end
    end
    let(:outra_viagem) do
      cotacao.dup.tap do |nova|
        nova.id_cotacao = 'c-3'
        nova.pedido = cotacao.pedido.merge('destinos' => ['PT'], 'corrige_a_anterior' => false)
        nova.save!
      end
    end
    let(:cotadas) { [cotacao] }

    before do
      allow(cotar).to receive(:execute) do |_argumentos, delivery:|
        delivery.trocar_cartao(comparativo.cartao(cotadas.shift))
        JSON.generate(planos: [{ codigo: 'P1' }], pdf_vai_junto: true)
      end
    end

    def cotou(fila:)
      ferramentas.pedidos_na_fila = fila
      cotar_na_ligacao
    end

    def comparativos_enviados = publicas.map { |mensagem| mensagem.content_attributes[comparativo::CHAVE] }

    it 'o comparativo pronto fica segurado, e a saída diz que ele sai em instantes, sem anunciar', :aggregate_failures do
      saida = cotou(fila: 2)

      expect(publicas).to be_empty
      expect(saida).not_to have_key('enviado_na_ligacao')
      expect(saida['segurado']).to include('Sai em instantes', 'o comparativo dos planos em PDF', 'Não precisa anunciar')
    end

    it 'a cotação corrigida sai e a segurada, com o dado errado, nunca sai' do
      cotadas << corrigida
      cotou(fila: 2)
      cotou(fila: 1)
      ferramentas.soltar_comparativo

      expect(comparativos_enviados).to eq([corrigida.id])
    end

    it 'outra viagem pedida junto (sem corrige_a_anterior) não apaga a primeira: as duas saem, a primeira antes' do
      cotadas << outra_viagem
      cotou(fila: 2)
      cotou(fila: 1)

      expect(comparativos_enviados).to eq([cotacao.id, outra_viagem.id])
    end

    it 'a fila esvaziou sem outra cotação (o pedido era outra coisa): a segurada sai na hora de soltar' do
      cotou(fila: 2)
      ferramentas.soltar_comparativo
      ferramentas.soltar_comparativo

      expect(comparativos_enviados).to eq([cotacao.id])
    end

    it 'com um pedido só, sai na hora, como antes' do
      cotou(fila: 1)

      expect(comparativos_enviados).to eq([cotacao.id])
    end
  end

  it 'a saída que não é JSON ganha o aviso no fim' do
    saida = described_class.na_saida('Cotação feita.', enviados: [], nao_enviados: ['a cotação em PDF'])

    expect(saida).to start_with("Cotação feita.\nNão saiu para o cliente: a cotação em PDF.")
  end
end
