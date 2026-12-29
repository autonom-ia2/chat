require 'rails_helper'

# O botão de UM registro só leva a um id que uma leitura deste turno trouxe
# (#590). `leu?` confere contra o TEXTO que a leitura devolve, então este
# arquivo lê pela `Consulta` de verdade: se o formato da leitura mudar, falha
# aqui, e não calado em produção.
RSpec.describe Autonomia::Guide::Contexto do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:contexto) { described_class.new(account: conta, user: admin) }
  let!(:caixa) { create_crm_inbox(account: conta, name: 'Sinistros', members: [admin]) }

  def ler_caixas(campos: nil)
    contexto.lido(contexto.consulta.ler('inboxes', {}, {}, campos: campos, teto: 6_000))
  end

  it 'reconhece o id que a leitura trouxe, com poucos campos ou com o registro inteiro', :aggregate_failures do
    ler_caixas(campos: %w[id name])
    expect(contexto.leu?(caixa.id)).to be(true)

    completo = described_class.new(account: conta, user: admin)
    completo.lido(completo.consulta.ler('inboxes', {}, {}, teto: 6_000))
    expect(completo.leu?(caixa.id.to_s)).to be(true)
  end

  # O 5 não pode passar porque a leitura trouxe o 55. O texto segue o formato
  # que o teste acima prova ser o da leitura de verdade.
  it 'não confunde um id com outro que começa pelos mesmos dígitos', :aggregate_failures do
    contexto.lido('[{"id":55,"name":"Comercial"},{"id":"77","name":"Vendas"}]')

    expect(contexto.leu?(5)).to be(false)
    expect(contexto.leu?(7)).to be(false)
    expect(contexto.leu?(55)).to be(true)
    expect(contexto.leu?('77')).to be(true)
  end

  it 'não reconhece nada antes de ler' do
    expect(contexto.leu?(caixa.id)).to be(false)
  end

  # #4083 — o turno que cai depois de planejar uma tarefa longa guarda com que acesso ela nasceu.
  it 'a tarefa planejada deixa no turno o acesso de quem pediu, mesmo se o turno falhar', :aggregate_failures do
    pessoa = create(:user, account: conta, role: :agent)
    create(:inbox_member, inbox: caixa, user: pessoa)
    conversa = Autonomia::Guide::Conversa.create!(account: conta, user: pessoa, titulo: 'Contatos')
    turno = Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'arruma os contatos', tela: nil)
    com_turno = described_class.new(account: conta, user: pessoa, turno_id: turno.id)

    com_turno.tarefa_planejada(Autonomia::Guide::Tarefa.new(status: Autonomia::Guide::Tarefa::AMOSTRA_PRONTA))
    Autonomia::Guide::Turno.falhar(turno.pedido_id, { 'erro' => 'StandardError' })
    expect(turno.reload.diagnostico).to include('erro' => 'StandardError', 'acesso' => hash_including('caixas' => [caixa.id]))

    InboxMember.find_by(inbox: caixa, user: pessoa).destroy!
    expect(Autonomia::Guide::AcessoDoTurno.de(conta, pessoa).esconde?(turno)).to be(true)
  end

  # #934 (AC-CT5) — uma ação em lote aponta registros pelo corpo. Um id chutado
  # ao lado dos lidos não passa, em qualquer rota.
  describe '#nao_lidos com o corpo' do
    before { contexto.lido('[{"id":881},{"id":882}]') }

    it 'confere `ids`, `*_ids` e `*Ids` do corpo, além do caminho', :aggregate_failures do
      expect(contexto.nao_lidos({}, { card_ids: [881, 99_999] })).to eq('card_ids' => '99999')
      expect(contexto.nao_lidos({}, { ids: %w[881 882] })).to eq({})
      expect(contexto.nao_lidos({}, { 'labelIds' => [7] })).to eq('labelIds' => '7')
      expect(contexto.nao_lidos({ 'id' => 5 }, { ids: [881, 3] })).to eq('id' => 5, 'ids' => '3')
    end

    it 'não confunde outros campos do corpo com lista de ids' do
      expect(contexto.nao_lidos({}, { title: 'x', stage_id: 4, payload: { ids: [1] }, inbox_id: 9 })).to eq({})
    end
  end

  # #636 — uma pergunta com várias partes chama `mostrar_tela` mais de uma vez;
  # antes só a última sobrevivia (#590), e o botão das outras partes sumia.
  describe '#mostrar' do
    let(:tela_a) { { route_name: 'labels_list', params: {}, highlight: nil, rotulo: 'Etiquetas' } }
    let(:tela_b) { { route_name: 'settings_inbox_show', params: { 'inboxId' => '1' }, highlight: nil, rotulo: 'Caixa' } }

    it 'guarda as telas na ordem em que o modelo chamou' do
      contexto.mostrar(tela_a)
      contexto.mostrar(tela_b)

      expect(contexto.telas).to eq([tela_a, tela_b])
      expect(contexto.tela).to eq(tela_a)
    end

    it 'não repete a mesma tela (rota + parâmetros)' do
      contexto.mostrar(tela_a)
      contexto.mostrar(tela_a)

      expect(contexto.telas).to eq([tela_a])
    end

    it 'para no teto de 5 telas' do
      6.times { |i| contexto.mostrar(route_name: 'r', params: { 'x' => i.to_s }) }

      expect(contexto.telas.size).to eq(5)
    end
  end

  describe '#artigo_lido' do
    it 'guarda os artigos na ordem de leitura, sem repetir a referência' do
      contexto.artigo_lido(ref: '02-04', titulo: 'Conectar o WhatsApp')
      contexto.artigo_lido(ref: '02-05', titulo: 'Conectar o Instagram')
      contexto.artigo_lido(ref: '02-04', titulo: 'Conectar o WhatsApp')

      expect(contexto.artigos).to eq([{ ref: '02-04', titulo: 'Conectar o WhatsApp' },
                                      { ref: '02-05', titulo: 'Conectar o Instagram' }])
      expect(contexto.artigo).to eq(ref: '02-04', titulo: 'Conectar o WhatsApp')
    end

    it 'para no teto de 5 artigos' do
      6.times { |i| contexto.artigo_lido(ref: i.to_s, titulo: "Artigo #{i}") }

      expect(contexto.artigos.size).to eq(5)
    end
  end

  # Entrega 2 — o Answerer pergunta a cada rodada de ferramentas o que a pessoa escreveu no meio do trabalho.
  describe '#mensagens_novas' do
    let(:pedido) { Autonomia::Guide::Pedido.abrir(account: conta, user: admin) }
    let(:conversa) { Autonomia::Guide::Conversa.create!(account: conta, user: admin, titulo: 'teste') }
    let(:com_pedido) { described_class.new(account: conta, user: admin, pedido_id: pedido) }

    def escrever(texto, arquivos: [], onde: {})
      nova = SecureRandom.uuid
      Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: nova, pergunta: texto, tela: 'home')
      Autonomia::Guide::Pedido.acrescentar(pedido, account: conta, user: admin, nova: nova, mensagem: texto, arquivos: arquivos, onde: onde)
      nova
    end

    it 'sem pedido (bateria e specs), nada chega' do
      expect(contexto.mensagens_novas).to eq(textos: [], telas: [], documentos: [])
    end

    # Quem decide o destino da mensagem lida é o fim do turno (`ChatJob#encerrar`): aqui ela só passa para as lidas.
    it 'entrega o texto na ordem e guarda as mensagens como lidas', :aggregate_failures do
      primeira = escrever('pensei melhor')
      segunda = escrever('pare')

      expect(com_pedido.mensagens_novas).to eq(textos: ['pensei melhor', 'pare'], telas: [nil, nil], documentos: [])
      expect(com_pedido.mensagens_novas).to eq(textos: [], telas: [], documentos: [])
      expect(Autonomia::Guide::Pedido.lidas(pedido).pluck('id')).to eq([primeira, segunda])
    end

    # #4083 — a tela manda todos os arquivos da conversa: o que a pergunta já trouxe não é lido de novo.
    it 'lê só o arquivo que foi junto da mensagem, uma vez', :aggregate_failures do
      antigo, novo = %w[contrato logo].map do |nome|
        blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("texto do #{nome}"), filename: "#{nome}.txt", content_type: 'text/plain',
                                                      metadata: Autonomia::Guide::Arquivos.metadata(conta))
        Autonomia::Guide::Arquivos.assinar(blob)
      end
      com_arquivo = described_class.new(account: conta, user: admin, pedido_id: pedido, arquivos: [antigo])
      escrever('usa este logo', arquivos: [antigo, novo])

      expect(com_arquivo.mensagens_novas)
        .to eq(textos: ['usa este logo'], telas: [nil], documentos: [{ name: 'logo.txt', text: 'texto do logo' }])
      escrever('e agora?', arquivos: [antigo, novo])
      expect(com_arquivo.mensagens_novas).to eq(textos: ['e agora?'], telas: [nil], documentos: [])
    end

    # #4197 — a pessoa seleciona e escreve "esses" enquanto o Guia trabalha: ele precisa saber quais são, com a mesma
    # leitura prévia da pergunta comum (`Tela`). Nada é dublado.
    describe 'a tela de quando a mensagem foi escrita' do
      let(:agente) { create(:user, account: conta, role: :agent) }
      let(:pedido) { Autonomia::Guide::Pedido.abrir(account: conta, user: agente) }
      let(:do_agente) { described_class.new(account: conta, user: agente, pedido_id: pedido, onde: { 'tela' => 'home' }) }
      let(:outra_caixa) { create_crm_inbox(account: conta, name: 'Comercial', members: [admin]) }
      let(:visivel) { conversa_na(caixa, 'Ana') }
      let(:oculta) { conversa_na(outra_caixa, 'Caio') }

      before { caixa.add_members([agente.id]) }

      def conversa_na(inbox, nome)
        create_crm_conversation(account: conta, inbox: inbox, contact: conta.contacts.create!(name: nome))
      end

      def selecionando(*ids)
        { 'tela' => 'inbox_dashboard',
          'contexto_tela' => { 'rota' => 'inbox_dashboard', 'selecionados' => { 'recurso' => 'conversations', 'ids' => ids, 'total' => ids.size } } }
      end

      def mandar(texto, onde)
        Autonomia::Guide::Pedido.acrescentar(pedido, account: conta, user: agente, nova: SecureRandom.uuid, mensagem: texto, onde: onde)
      end

      it 'traz a seleção que a pessoa enxerga, e o que ela não vê fica de fora', :aggregate_failures do
        mandar('resolve essas', selecionando(visivel.display_id, oculta.display_id))

        tela = do_agente.mensagens_novas[:telas].first

        expect(tela).to include('Tela atual: inbox_dashboard.', "ids #{visivel.display_id} (2 selecionados na tela)",
                                '1 dos selecionados não está visível')
        expect(do_agente.leu?(visivel.display_id)).to be(true)
        expect(do_agente.leu?(oculta.display_id)).to be(false)
      end

      it 'traz o registro aberto que só o endereço da tela diz' do
        mandar('liga esta', { 'tela' => 'automacoes_editar', 'parametros' => { 'id' => 42 } })

        expect(do_agente.mensagens_novas[:telas].first).to include('Tela atual: automacoes_editar. Registro aberto na tela: id=42.')
      end

      it 'só repete a tela quando ela muda', :aggregate_failures do
        mandar('oi', { 'tela' => 'home' })
        mandar('resolve essa', selecionando(visivel.display_id))
        mandar('agora', selecionando(visivel.display_id))
        mandar('volta', { 'tela' => 'home' })

        telas = do_agente.mensagens_novas[:telas]

        expect(telas.map(&:present?)).to eq([false, true, false, true])
        expect(telas.last).to include('Tela atual: home.')
      end
    end

    # #4083 — o passo aparece quando começa, com o que está sendo lido.
    it 'anota a etapa no pedido antes de cada ferramenta', :aggregate_failures do
      com_pedido.comecar_chamada({ 'name' => 'ler_da_conta', 'arguments' => '{"recurso":"conversations","pagina":"2"}' })
      expect(Autonomia::Guide::Pedido.ler(pedido, account: conta, user: admin)['andamento'])
        .to eq('rodada' => 0, 'etapa' => 'ler_da_conta', 'sobre' => 'conversations')

      com_pedido.comecar_chamada({ 'name' => 'ler_da_central', 'arguments' => 'quebrado' })
      expect(Autonomia::Guide::Pedido.ler(pedido, account: conta, user: admin)['etapa']).to eq('ler_da_central')
    end

    # #4082 — a pessoa lê o que ele vai fazer, nas palavras dele, em toda pergunta.
    it 'mostra a frase que veio com a ferramenta, junto do passo' do
      com_pedido.comecar_chamada({ 'name' => 'ler_da_conta', 'arguments' => { fala: "Vou olhar\nas vendas.", recurso: 'crm/cards' }.to_json })

      expect(Autonomia::Guide::Pedido.ler(pedido, account: conta, user: admin)['andamento'])
        .to eq('rodada' => 0, 'etapa' => 'ler_da_conta', 'sobre' => 'crm/cards', 'fala' => 'Vou olhar as vendas.')
    end

    it 'sem pedido (bateria e specs), não há tela para avisar', :aggregate_failures do
      expect(contexto.ao_vivo).to be_nil
      expect { contexto.comecar_chamada({ 'name' => 'ler_da_conta', 'arguments' => '{}' }) }.not_to raise_error
    end
  end
end
