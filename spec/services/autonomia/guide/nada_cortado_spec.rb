require 'rails_helper'

# Nada do que o Guia sabe some no caminho até o modelo (#3893, termo 1.1 do #4080).
#
# Olha o pedido FINAL, o `input` que sai para o modelo, e não o que o `Chat` passou adiante: foi no meio do caminho que
# a memória era cortada. Cada item leva um sinal no começo e outro no fim, e os dois têm de chegar. Se este arquivo
# falhar porque entrou uma rota nova, o conserto nunca é tirar a rota: é devolver à memória o lugar dela.
# rubocop:disable RSpec/DescribeClass
RSpec.describe 'Guia: nada cortado no caminho até o modelo' do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:registro) { Autonomia::Guide::Registro.new }
  let(:guia) do
    Autonomia::Agents::Agent.create!(account: conta, name: 'Guia', agent_type: 'custom', status: :active, enabled: false,
                                     instruction: 'Você é o Guia.', scaffold: Autonomia::Guide::Seed::GUIDE_SCAFFOLD,
                                     config: { 'system_key' => Autonomia::Guide::Seed::SYSTEM_KEY, 'with_knowledge' => false })
  end
  let(:pedidos) { [] }
  let(:rotas_novas) { Array.new(100) { |n| "recurso_novo_de_teste/#{n}/detalhes" } }

  before do
    cliente = instance_double(Crm::Ai::ResponsesClient)
    allow(cliente).to receive(:create_with_tool_executor) do |**corpo|
      pedidos << corpo
      { text: { reply: 'ok', confidence: 1.0, should_handoff: false, handoff_reason: nil, used_snippet_ids: [],
                answered_from_knowledge: false }.to_json }
    end
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
    allow(Crm::Ai::CredentialResolver).to receive(:new)
      .and_return(instance_double(Crm::Ai::CredentialResolver, resolve: { api_key: 'chave-de-teste' }))
    allow(Autonomia::Guide::Seed).to receive(:ready_agent_for).and_return(guia)
    sem_diagnostico
  end

  def sem_diagnostico
    allow(Autonomia::Agents::Retriever).to receive(:new)
      .and_return(instance_double(Autonomia::Agents::Retriever, retrieve: []))
  end

  def diagnostico_com(achados)
    fluxo = instance_double(Autonomia::Agents::KnowledgeEntry, content: "### Canal parado\n- diagnostic: channel\n")
    allow(Autonomia::Agents::Retriever).to receive(:new)
      .and_return(instance_double(Autonomia::Agents::Retriever, retrieve: [fluxo]))
    allow(Autonomia::Guide::Diagnostics).to receive(:run).and_return(achados)
  end

  def catalogo_de(recursos)
    allow(Autonomia::Guide::Consulta).to receive(:new).and_wrap_original do |original, **kwargs|
      original.call(**kwargs).tap { |consulta| allow(consulta).to receive(:catalogo).and_return(recursos) }
    end
  end

  def catalogo_real = Autonomia::Guide::Consulta.new(account: conta, user: admin).catalogo

  # Uma frase do tamanho máximo, com sinal nas duas pontas.
  def cheia(nome) = "INICIO-#{nome} #{'a' * 200}"[0, 200 - nome.length - 5] + " FIM-#{nome}"

  def encher_a_memoria
    (Array.new(12) { |n| ["pessoa#{n}", admin] } + Array.new(20) { |n| ["empresa#{n}", nil] }).map do |nome, dono|
      Autonomia::Guide::Memoria.create!(account: conta, user: dono, autor_id: admin.id, texto: cheia(nome)).texto
    end
  end

  def comecar_revisao
    Autonomia::Guide::Revisao.create!(account: conta, user: admin, status: 'rodando', titulo: 'Reclamações de outubro',
                                      pedido: 'Por quê', selecao: {}, ids: [1, 2, 3], limite: 300)
  end

  def encher_o_que_ele_fez
    conversa = Autonomia::Guide::Conversa.create!(account: conta, user: admin, titulo: 'teste')
    Array.new(12) do |n|
      execucao = Autonomia::Guide::Execucao.abrir(account: conta, user: admin)
      execucao.registrar_passo(acao: 'POST labels', frase: "INICIO-FEITO#{n} #{'g' * 120} FIM-FEITO#{n}", feito: true)
      Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'faz', tela: 'home')
                             .update!(execution_id: execucao.id)
    end
  end

  def tela_cheia
    { 'rota' => 'inbox_dashboard',
      'aberto' => Array.new(3) { |n| { 'recurso' => 'contacts', 'id' => conta.contacts.create!(name: "Aberto #{n} #{'b' * 200}").id } },
      'selecionados' => { 'recurso' => 'contacts', 'ids' => Array.new(50) { |n| conta.contacts.create!(name: "Cliente #{n}").id }, 'total' => 50 },
      'filtros' => { 'busca' => "#{'c' * 900}FIM-DO-FILTRO" } }
  end

  def perguntar(fala, **)
    Autonomia::Guide::Chat.new(account: conta, user: admin, message: fala, registro: registro, **).perform
    pedidos.last[:input].map { |mensagem| [mensagem[:role], mensagem[:content].pluck(:text).join] }
  end

  it 'com tudo cheio e 100 rotas novas, memória, revisão, tela, diagnóstico e fala chegam inteiros', :aggregate_failures do
    anotacoes = encher_a_memoria
    comecar_revisao
    encher_o_que_ele_fez
    diagnostico_com(Array.new(30) { |n| "INICIO-CAIXA#{n} #{'d' * 250} FIM-CAIXA#{n}" })
    catalogo_de(catalogo_real + rotas_novas)
    historico = Array.new(20) { |n| { role: n.even? ? 'user' : 'assistant', content: 'h' * 3_900 } }
    fala = "COMECO-DA-FALA #{'e' * 6_000} FIM-DA-FALA"

    mensagens = perguntar(fala, history: historico, tela: tela_cheia)
    tudo = mensagens.map(&:last).join("\n")

    expect(anotacoes.map(&:length).uniq).to eq([200])
    expect(anotacoes.reject { |texto| tudo.include?(texto) }).to eq([])
    expect(tudo).to include('recurso_novo_de_teste/(0/detalhes, 1/detalhes', ', 99/detalhes)', 'Reclamações de outubro',
                            'acao parar.', 'com acao ler.]', 'FIM-DO-FILTRO', '(50 selecionados na tela)')
    expect(mensagens.last).to eq(['user', fala])
    expect((4..11).reject { |n| tudo.include?("FIM-FEITO#{n} (feito)") }).to eq([])
    # O diagnóstico sai em itens inteiros e diz quantos faltaram.
    inteiros = (0...30).count { |n| tudo.include?("INICIO-CAIXA#{n} #{'d' * 250} FIM-CAIXA#{n}\n") }
    expect(inteiros).to eq(14)
    expect(tudo.scan('INICIO-CAIXA').size).to eq(inteiros)
    expect(tudo).to include("- e mais #{30 - inteiros} além destes")
    expect(registro.diagnostico['acesso']).to eq('permissoes' => ['administrator'], 'caixas' => [], 'times' => [])
    expect(registro.diagnostico['contexto']).to include('cortes' => ['diagnostico'], 'fala' => fala.length)
  end

  it 'o tamanho do catálogo não muda uma letra das outras camadas' do
    encher_a_memoria
    comecar_revisao
    blocos = [[], catalogo_real, Array.new(5_000) { |n| "recurso_#{n}" }].map do |recursos|
      catalogo_de(recursos)
      perguntar('oi').map(&:last).reject { |texto| texto.start_with?('Agora') }.join("\n").split('O QUE VOCÊ JÁ SABE').last
    end

    expect(blocos.uniq.size).to eq(1)
  end

  # O que muda pouco vem antes do histórico: o provedor guarda em cache o começo que se repete.
  it 'duas perguntas da mesma conversa têm o mesmo começo até o fim do histórico anterior', :aggregate_failures do
    encher_a_memoria
    antes = [{ role: 'user', content: 'oi' }, { role: 'assistant', content: 'Olá!' }]
    primeira = perguntar('quantas caixas eu tenho?', history: antes, route_context: 'home')
    segunda = perguntar('e etiquetas?', route_context: 'inbox_dashboard',
                                        history: antes + [{ role: 'user', content: 'quantas caixas eu tenho?' },
                                                          { role: 'assistant', content: 'Três.' }])

    expect(primeira.first(3).map(&:last)).to match([a_string_including('RECURSOS QUE VOCÊ PODE LER', 'O QUE VOCÊ JÁ SABE'), 'oi', 'Olá!'])
    expect(segunda.first(3)).to eq(primeira.first(3))
    expect(pedidos.pluck(:instructions).uniq.size).to eq(1)
  end

  # O aviso do Guia é um turno da conversa, e entra na mais recente da pessoa: não pode tirar dela o que foi dito.
  describe 'com 30 avisos depois da última pergunta' do
    let(:conversa) { Autonomia::Guide::Conversa.create!(account: conta, user: admin, titulo: 'teste') }
    let(:chegou) { perguntar(fala, history: conversa.historico).map(&:last) }

    before do
      Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'quais são os meus funis?', tela: 'home')
                             .update!(resposta: 'Vendas e Renovação.', status: 'done')
      30.times do |n|
        aviso = Autonomia::Guide::Aviso.create!(account: conta, user: admin, chave: "teste-#{n}", gravidade: 'agir', texto: "Aviso #{n}.")
        aviso.update!(turno: Autonomia::Guide::Turno.do_aviso(conversa, aviso))
      end
    end

    describe 'e ela continua o assunto' do
      let(:fala) { 'e o segundo?' }

      it 'o modelo recebe a pergunta e a resposta de antes' do
        expect(chegou).to include('quais são os meus funis?', 'Vendas e Renovação.')
        expect(chegou.last).to eq(fala)
      end

      it 'a reescrita da busca também recebe a pergunta de antes' do
        allow(Autonomia::Guide::ReescritaAdiantada).to receive(:new).and_call_original
        chegou

        expect(Autonomia::Guide::ReescritaAdiantada).to have_received(:new) do |historico:, **|
          expect(historico.last(Autonomia::Agents::RetrievalQuery::MENSAGENS).pluck(:content)).to include('quais são os meus funis?')
        end
      end
    end

    describe 'e ela pergunta sobre o aviso' do
      let(:fala) { 'o que é esse aviso?' }

      it 'o modelo recebe os três últimos avisos com o número, logo depois da conversa', :aggregate_failures do
        ultimos = Autonomia::Guide::Aviso.order(:id).last(3).map { |aviso| "#{aviso.texto}\n(aviso #{aviso.id})" }

        expect(chegou[chegou.index('Vendas e Renovação.') + 1, 3]).to eq(ultimos)
        expect(chegou.count { |texto| texto.include?("\n(aviso ") }).to eq(3)
        expect(chegou.last).to eq(fala)
      end
    end
  end

  it 'a mensagem maior do que cabe vai inteira num documento, e a fala leva o começo e o fim', :aggregate_failures do
    anotacoes = encher_a_memoria

    mensagens = perguntar("COMECO #{'f' * 10_000} MEIO #{'f' * 10_000} resuma isto")

    expect(mensagens.last.last).to start_with('COMECO').and include(Autonomia::Guide::Memorias::AVISO_DA_FALA).and end_with('resuma isto')
    expect(mensagens.last.last).not_to include('MEIO')
    expect(mensagens.last.last.length).to be <= Autonomia::Agents::Config::MAX_COMPOSED_QUERY_CHARS
    expect(mensagens.map(&:last).join).to include(Autonomia::Guide::Memorias::NOME_DA_FALA, ' MEIO ')
    expect(anotacoes.reject { |texto| mensagens.first.last.include?(texto) }).to eq([])
    expect(registro.diagnostico['contexto']['cortes']).to eq(['fala'])
  end

  it 'as anotações cheias cabem na reserva de tokens de cada camada', :aggregate_failures do
    frase = 'Quando o cliente pedir a segunda via do boleto, mandar para a equipe de cobrança e avisar o gerente da conta no mesmo dia. ' * 2
    12.times { Autonomia::Guide::Memoria.create!(account: conta, user: admin, autor_id: admin.id, texto: frase.first(200).strip) }
    20.times { Autonomia::Guide::Memoria.create!(account: conta, autor_id: admin.id, texto: frase.first(200).strip) }

    empresa, pessoa = Autonomia::Guide::Memoria.bloco(conta, admin).split('Sobre a pessoa:')

    expect(Autonomia::Agents::OrcamentoDeContexto.tokens(empresa)).to be <= 2_000
    expect(Autonomia::Agents::OrcamentoDeContexto.tokens(pessoa)).to be <= 900
  end
end
# rubocop:enable RSpec/DescribeClass
