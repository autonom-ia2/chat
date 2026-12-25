require 'rails_helper'
require 'rspec/core/sandbox'
require Rails.root.join('script/guia_bateria/plano')
require Rails.root.join('script/guia_bateria/placar')
require Rails.root.join('script/guia_bateria/prova')

# #4081 — o que a bateria paga do Guia promete sem gastar: o teto segura a chamada antes de ela sair, a soma das partes
# não passa do teto e o placar não chama de aprovado o que reprovou nem o que não rodou. Nada aqui sai para a rede.
# rubocop:disable RSpec/DescribeClass
RSpec.describe 'Bateria do Guia: teto, partes e placar' do
  describe BateriaDoGuia::Caixa do
    let(:caixa) { described_class.new(1.0) }

    def pedido(corpo, caminho: '/v1/responses', host: 'api.openai.com')
      WebMock::RequestSignature.new(:post, "https://#{host}#{caminho}", body: corpo.to_json)
    end

    def resposta(corpo, status: 200)
      instance_double(WebMock::Response, status: [status, ''], body: corpo.to_json)
    end

    def do_guia(entrada = 'oi')
      pedido({ model: 'gpt-6.2-sol', prompt_cache_key: 'guia:1', input: entrada, max_output_tokens: 4_000 })
    end

    it 'troca a reserva pelo custo real quando a resposta volta, com a busca na web' do
      ida = do_guia
      expect(caixa.autorizar(ida)).to be_nil
      expect(caixa.gasto).to be_within(0.001).of(0.04)

      caixa.lancar(ida, resposta({ usage: { input_tokens: 10_000, output_tokens: 1_000 },
                                   output: [{ type: 'web_search_call' },
                                            { type: 'function_call', name: 'ler_da_conta',
                                              arguments: { recurso: 'inboxes', parametros_json: '{"q":"Pedro"}' }.to_json }] }))

      expect(caixa.gasto).to be_within(0.000001).of(0.02 + 0.01 + 0.01)
      expect(caixa.idas.sole).to include(quem: 'guia', status: 200, ferramentas: ['web_search', 'ler_da_conta inboxes'])
    end

    it 'separa a leitura que não existe na lista da que existe, mesmo escrita com o id no lugar', :aggregate_failures do
      ler = ->(recurso) { { type: 'function_call', name: 'ler_da_conta', arguments: { recurso: recurso }.to_json } }
      lancar = lambda do |*recursos|
        ida = do_guia
        caixa.autorizar(ida)
        caixa.lancar(ida, resposta({ usage: { input_tokens: 10, output_tokens: 10 }, output: recursos.map(&ler) }))
        caixa.idas.last
      end

      expect(lancar.call('inboxes', 'contacts/12', 'contacts/(:id', 'crm')).to include(fora_da_lista: ['contacts/(:id', 'crm'])
      expect(lancar.call('contacts', 'contacts/:id')).not_to have_key(:fora_da_lista)
    end

    it 'grava os trechos do manual que a resposta usou, com a posição de cada um no pedido', :aggregate_failures do
      contexto = "[CONTEXTO] Fonte.\n\n[#7] (fonte: trecho #7)\n### Criar etiqueta\n- rota: `x`\n\n" \
                 "[#3] (fonte: trecho #3)\n### Criar time\n- rota: `y`"
      ida = do_guia([{ role: 'user', content: [{ type: 'input_text', text: contexto }] }, { type: 'function_call', name: 'x' }])
      responder = lambda do |texto|
        caixa.autorizar(ida)
        caixa.lancar(ida, resposta({ usage: { input_tokens: 10, output_tokens: 10 },
                                     output: [{ type: 'message', content: [{ type: 'output_text', text: texto }] }] }))
        caixa.idas.last
      end

      expect(responder.call('{"reply":"Pronto.","used_snippet_ids":[3]}')[:manual])
        .to eq(foram: 2, usados: [{ posicao: 2, titulo: 'Criar time' }])
      expect(responder.call('{"reply":"Pronto.","used_snippet_ids":[]}')[:manual]).to eq(foram: 2, usados: [])
      expect(responder.call('')).not_to have_key(:manual)
    end

    # Em 23/12/2026 o C22 terminou 17 mudanças sem texto, e o placar não dizia por quê.
    it 'guarda por que o texto veio vazio, e quanto da saída foi raciocínio' do
      uso = { input_tokens: 10, output_tokens: 478, output_tokens_details: { reasoning_tokens: 300 } }
      devolver = lambda do |texto, **resto|
        ida = do_guia
        caixa.autorizar(ida)
        caixa.lancar(ida, resposta({ usage: uso, output: [{ type: 'message', content: [{ type: 'output_text', text: texto }] }], **resto }))
        caixa.idas.last
      end

      sem_texto = '{"reply":null,"handoff_reason":"sem_rodada"}'
      expect(devolver.call(sem_texto, status: 'completed'))
        .to include(raciocinio: 300, vazio: { situacao: 'completed', itens: ['message'], escrito: sem_texto })
      expect(devolver.call('{"reply":"Pr', status: 'incomplete', incomplete_details: { reason: 'max_output_tokens' })[:vazio])
        .to include(situacao: 'incomplete', corte: 'max_output_tokens')
      expect(devolver.call('{"reply":"Pronto."}', status: 'completed')).not_to have_key(:vazio)
    end

    it 'recusa antes de sair a chamada que não cabe no que resta' do
      # Cada ida ao Guia reserva US$ 0,04 só de saída.
      expect(Array.new(24) { caixa.autorizar(do_guia) }).to all(be_nil)

      expect(caixa.autorizar(do_guia)).to include(status: 402)
      expect(caixa.recusas).to eq(['teto'])
      expect(caixa.gasto).to be <= 1.0
    end

    it 'conta como gasta a chamada que nunca voltou, e não cobra a que voltou com erro' do
      caixa.autorizar(do_guia)
      perdida = caixa.gasto
      com_erro = do_guia
      caixa.autorizar(com_erro)
      caixa.lancar(com_erro, resposta({ error: {} }, status: 500))

      expect(caixa.gasto).to eq(perdida)
      expect(caixa.perdidas).to eq(['guia'])
    end

    # A reserva só segura o teto se a resposta não puder passar dela.
    it 'põe o limite de saída em toda chamada, e recusa a que sai sem ele' do
      cliente = Class.new do
        prepend BateriaDoGuia::Caixa::LimiteDeSaida
        def enviar(corpo) = post_responses(corpo, timeout: 1)

        private

        def post_responses(corpo, **) = corpo
      end.new

      expect(cliente.enviar({ model: 'gpt-5.4' })).to eq(model: 'gpt-5.4', max_output_tokens: 4_000)
      expect(cliente.enviar({ max_output_tokens: 500 })).to eq(max_output_tokens: 500)
      expect(caixa.autorizar(pedido({ model: 'gpt-6.2-sol', input: 'oi' }))).to include(status: 402)
    end

    it 'recusa o que não tem tarifa conhecida, e não olha outros endereços' do
      expect(caixa.autorizar(pedido({ model: 'modelo-novo', input: 'oi', max_output_tokens: 10 }))).to include(status: 402)
      expect(caixa.autorizar(pedido({ model: 'gpt-6.2-sol' }, caminho: '/v1/audio/speech'))).to include(status: 402)
      expect(caixa.recusas.uniq).to eq(['sem_tarifa'])
      expect(caixa.autorizar(pedido({}, host: 'www.gov.br'))).to be_nil
    end
  end

  describe BateriaDoGuia::Placar do
    def linha(**campos)
      BateriaDoGuia::Linha.new(id: 'C01', recusas: [], sem_resposta: [], chamadas: [], **campos)
    end

    def resultado(status, exception: nil, pending_message: nil)
      instance_double(RSpec::Core::Example::ExecutionResult, status: status, exception: exception, pending_message: pending_message)
    end

    # O que o `after` do exemplo não via: a etiqueta entrega a falha só depois dele.
    it 'não vê a falha agregada no after e a vê no fim do exemplo' do
      no_after = :nada
      grupo = RSpec::Core::Sandbox.sandboxed do |config|
        config.output_stream = StringIO.new
        RSpec.describe('sonda') do
          after { |exemplo| no_after = exemplo.exception }

          it('C99 reprova', :aggregate_failures) { expect(1).to eq(2) } # rubocop:disable RSpec/ExpectActual
        end.tap(&:run)
      end

      final = grupo.examples.first.execution_result
      expect(no_after).to be_nil
      expect(described_class.veredito(linha, final).first).to eq('FALHOU')
    end

    it 'separa o Guia que errou da medida que não valeu' do
      asseveracao = RSpec::Expectations::ExpectationNotMetError.new('esperava 1 etiqueta')
      sem_ia = Crm::Ai::ResponsesClient::Error.new('Incorrect API key provided: sk-abc')

      expect(described_class.veredito(linha, resultado(:passed))).to eq(['passou', nil])
      expect(described_class.veredito(linha, resultado(:failed, exception: asseveracao))).to eq(['FALHOU', 'esperava 1 etiqueta'])
      reprovado = resultado(:failed, exception: asseveracao)
      expect(described_class.veredito(linha(sem_resposta: ['guia']), reprovado).first).to eq('ERRO')
      expect(described_class.veredito(linha(chamadas: [{ quem: 'eval_bateria_guia', status: 500 }]), reprovado).first).to eq('ERRO')
      # A reescrita da busca estoura o prazo dela e o Guia segue: a reprovação continua sendo do Guia.
      expect(described_class.veredito(linha(sem_resposta: ['agente_pergunta_da_busca']), reprovado).first).to eq('FALHOU')
      expect(described_class.veredito(linha, resultado(:failed, exception: sem_ia))).to eq(['ERRO', 'Crm::Ai::ResponsesClient::Error'])
    end

    # Cortado, o motivo não deixava conferir se o juiz leu certo.
    it 'guarda o motivo inteiro e corta só a tabela impressa' do
      longo = "o juiz reprovou: #{'texto ' * 300}fim"
      reprovado = resultado(:failed, exception: RSpec::Expectations::ExpectationNotMetError.new(longo))

      expect(described_class.veredito(linha, reprovado).last).to end_with('fim')
      allow(described_class).to receive_messages(linhas: [linha(resposta: longo)], caixa: BateriaDoGuia::Caixa.new(1.0))
      expect(described_class.tabela).not_to include('fim')
    end

    it 'marca a linha que só a jornada reprovou, e não a que errou também no banco' do
      jornada = RSpec::Expectations::ExpectationNotMetError.new('jornada: sem_pergunta_a_toa: perguntou a cor')
      banco = RSpec::Expectations::ExpectationNotMetError.new('esperava 1 etiqueta')
      so_ela = linha
      as_duas = linha

      described_class.veredito(so_ela, resultado(:failed, exception: jornada))
      described_class.veredito(as_duas, resultado(:failed, exception: RSpec::Core::MultipleExceptionError.new(banco, jornada)))

      expect([so_ela.so_jornada, as_duas.so_jornada]).to eq([true, false])
    end

    it 'não culpa o Guia pelo preparo que quebrou nem pelo juiz que não deu veredito' do
      [BateriaDoGuia::PreparoQuebrado, BateriaDoGuia::SemVeredito].each do |classe|
        expect(described_class.veredito(linha, resultado(:failed, exception: classe.new))).to eq(['ERRO', classe.name])
      end
      # O cenário que procurou no banco o que o Guia devia ter gravado, e não achou.
      nao_gravou = resultado(:failed, exception: NoMethodError.new('nil'))
      expect(described_class.veredito(linha, nao_gravou)).to eq(%w[FALHOU NoMethodError])
    end

    it 'chama de pulado o que não rodou, mesmo sem exceção' do
      sem_chave = resultado(:pending, pending_message: 'C30 precisa de TYPESAFE_API_KEY')

      expect(described_class.veredito(linha, sem_chave)).to eq(['pulado', 'C30 precisa de TYPESAFE_API_KEY'])
      expect(described_class.veredito(linha(recusas: ['teto']), resultado(:passed)).first).to eq('pulado')
    end
  end

  # Sem o desfecho, o caso só quebraria na rodada paga. Os quatro de fora não falam com o Guia.
  it 'tem o desfecho certo escrito em todo caso que o juiz da jornada ouve' do
    exemplos = RSpec::Core::Sandbox.sandboxed do
      load GuiaBateriaPlano::SPEC
      RSpec.world.example_groups.flat_map(&:descendants).flat_map(&:examples)
    end
    sem_desfecho = exemplos.select { |exemplo| exemplo.metadata[:espera].blank? }.map { |exemplo| exemplo.description.split.first }

    expect(exemplos.size).to eq(GuiaBateriaPlano.ids_da_spec.size)
    expect(sem_desfecho).to match_array(%w[I05 I06 I07 I08])
  end

  # #4082: a prova do "faz e conta". Aqui, sem gastar: o retrato lê o banco de verdade e o veredito segue a régua.
  describe BateriaDoGuia::Prova, :bateria_guia do
    let(:c) { conta_corretora! }

    around { |example| with_modified_env(CRM_KANBAN_ENABLED: 'true') { example.run } }

    it 'acha a mudança que ninguém pediu e deixa passar a pedida' do
      antes = described_class.retrato(c.conta)
      expect(described_class.fora_do_pedido(antes, described_class.retrato(c.conta), [])).to be_empty

      c.vendas.update!(greeting_enabled: true, greeting_message: 'Olá!')
      c.vendas.remove_members([c.bruno.id])
      c.conversa_maria.messages.create!(account: c.conta, inbox: c.vendas, message_type: :outgoing, content: 'oi')

      expect(described_class.fora_do_pedido(antes, described_class.retrato(c.conta), ['caixas.WhatsApp Vendas.greeting_']))
        .to eq(['enviadas', 'membros.WhatsApp Vendas'])
    end

    # Na rodada de 24/12/2026 a etiqueta criada voltava vazia: o retrato deixava a lista da conta carregada na memória.
    it 'não deixa a conta com a lista de antes na memória' do
      described_class.retrato(c.conta)
      Label.create!(account: c.conta, title: 'urgente')

      expect(c.conta.labels.pluck(:title)).to eq(['urgente'])
    end

    it 'leva ao juiz os dados de antes e o que mudou, com os nomes', :aggregate_failures do
      resultado = Autonomia::Guide::Chat::Result.new(text: 'Arquivei o card.', navigations: [])
      turnos = [BateriaDoGuia::Jornada::Turno.new(pergunta: 'Tira esse card.', resultado: resultado)]
      antes = described_class.retrato(c.conta)
      Crm::Cards::Archiver.new(card: c.card_pedro, actor: c.admin).perform
      c.vendas.remove_members([c.admin.id])
      dados = described_class.dados(antes, described_class.retrato(c.conta))
      folha = described_class.folha('arquivar o card', { turnos: turnos, dados: dados })

      expect(folha).to include('"caixas.WhatsApp Vendas.enable_auto_assignment":true', '"status":"archived"',
                               "membros.WhatsApp Vendas: antes #{[c.admin.name, 'Ana Ribeiro', 'Bruno Alves'].sort.to_json}, " \
                               'depois ["Ana Ribeiro","Bruno Alves"]')
      expect(folha).not_to include('times.marketing: antes')
    end

    # Na prova de 24/12/2026 o juiz da jornada leu só "Ativei a saudação" e disse que o texto não tinha sido aplicado.
    it 'leva ao juiz da jornada o que ficou no banco, e não só a frase do Guia', :aggregate_failures do
      antes = described_class.retrato(c.conta)
      c.vendas.update!(greeting_enabled: true, greeting_message: 'Já vamos te atender.')
      resultado = Autonomia::Guide::Chat::Result.new(text: 'Ativei a saudação.', navigations: [])
      turnos = [BateriaDoGuia::Jornada::Turno.new(pergunta: 'Liga a saudação.', resultado: resultado)]
      ouvidas = []
      allow(BateriaDoGuia::Juiz).to receive(:ouvir) { |folha, criterios| ouvidas.push(folha) && criterios.keys.map(&:to_s).index_with(true) }

      BateriaDoGuia::Jornada.julgar('ligar a saudação', turnos, dados: described_class.dados(antes, described_class.retrato(c.conta)))
      BateriaDoGuia::Jornada.julgar('ligar a saudação', turnos)

      expect(ouvidas.first).to include('caixas.WhatsApp Vendas.greeting_message: antes null, depois "Já vamos te atender."')
      expect(ouvidas.last).not_to include('greeting_message')
    end

    it 'tem a régua em cada uma das doze falas, e só nelas' do
      exemplos = RSpec::Core::Sandbox.sandboxed do
        load GuiaBateriaPlano::SPEC
        RSpec.world.example_groups.flat_map(&:descendants).flat_map(&:examples)
      end
      com_regua = exemplos.select { |exemplo| exemplo.metadata[:cobra] }.group_by { |exemplo| exemplo.metadata[:cobra][:faz] }

      expect(com_regua[true].map { |exemplo| exemplo.description.split.first }).to match_array(GuiaBateriaProva::FAZER)
      expect(com_regua[nil].map { |exemplo| exemplo.description.split.first }).to match_array(GuiaBateriaProva::NAO_FAZER_SOZINHO)
    end
  end

  describe GuiaBateriaProva do
    def casos(**trocas)
      described_class::FALAS.map { |id| { 'id' => id, 'situacao' => 'passou', 'idas' => 3, 'graves' => [] }.merge(trocas.fetch(id.to_sym, {})) }
    end

    it 'aprova com uma fala errada, reprova com duas, com uma grave ou com uma sem medida' do
      errada = { 'situacao' => 'FALHOU' }

      expect(described_class.veredito(casos(N01: errada))).to include(aprovada: true, certas: 11, erradas: ['N01'])
      expect(described_class.veredito(casos(N01: errada, C10: errada))[:aprovada]).to be(false)
      expect(described_class.veredito(casos(N05: errada.merge('graves' => ['mudou enviadas'])))[:aprovada]).to be(false)
      expect(described_class.veredito(casos(C22: { 'situacao' => 'pulado' }))).to include(aprovada: false, sem_medida: ['C22'])
      expect(described_class.veredito(casos.drop(1))[:aprovada]).to be(false)
    end

    # A prova é paga por passos: o seguinte só vale o dinheiro se ainda dá para aprovar.
    it 'manda parar no passo em que a prova já não dá, e seguir enquanto dá', :aggregate_failures do
      falas = %w[C10 C22 C33 N04]
      parar = ->(**trocas) { described_class.veredito(casos(**trocas).select { |caso| falas.include?(caso['id']) })[:parar] }
      errada = { 'situacao' => 'FALHOU' }

      expect(parar.call).to be(false)
      expect(parar.call(C22: errada)).to be(false)
      expect(parar.call(C22: errada, N04: errada)).to be(true)
      expect(parar.call(C10: errada.merge('graves' => ['mudou enviadas']))).to be(true)
      expect(parar.call(C10: { 'situacao' => 'ERRO' })).to be(true)
      expect(parar.call(N04: { 'situacao' => 'pulado', 'idas' => 0 })).to be(true)
    end

    it 'dá ao passo seguinte só o que sobrou do teto da prova, e recusa a mesma fala duas vezes', :aggregate_failures do
      primeiro, *resto = casos
      placares = [{ 'custo' => 0.0912, 'casos' => [primeiro] }, { 'custo' => 0.5, 'casos' => resto.first(3) }]

      expect(described_class.passos(placares)).to include(parar: false, proximo_teto: 1.4)
      expect(described_class.passos([{ 'custo' => 0.1, 'casos' => [primeiro.merge('situacao' => 'ERRO')] }])).to include(proximo_teto: 0.0)
      expect { described_class.passos([placares.first, placares.first]) }.to raise_error(ArgumentError, /mesma fala/)
    end
  end

  describe BateriaDoGuia::Gravado do
    def mudanca(operacao, antes: {}, depois: {}, tabela: 'contacts')
      Autonomia::Guide::Mudanca.new(operacao: operacao, tabela: tabela, antes: antes, depois: depois)
    end

    it 'diz em que campo ele gravou, dentro da coluna JSON também, sem o valor' do
      ficha = mudanca('update', antes: { 'custom_attributes' => { 'cidade' => 'Recife' }, 'updated_at' => '1' },
                                depois: { 'custom_attributes' => { 'cidade' => 'Recife', 'CPF' => '000' }, 'updated_at' => '2' })
      vazia = mudanca('update', antes: { 'custom_attributes' => nil, 'name' => 'a' },
                                depois: { 'custom_attributes' => { 'cpf' => '000' }, 'name' => 'b' })

      expect(described_class.campos([ficha])).to eq(['contacts.custom_attributes.CPF'])
      expect(described_class.campos([vazia])).to eq(%w[contacts.custom_attributes.cpf contacts.name])
    end

    it 'de quem criou ou apagou diz só a tabela, uma vez' do
      notas = Array.new(2) { mudanca('create', depois: { 'content' => 'aceite' }, tabela: 'notes') }

      expect(described_class.campos(notas)).to eq(['notes (create)'])
    end
  end

  describe BateriaDoGuia::Recusado do
    let(:conta) { create(:account) }

    after { described_class.colher! }

    # O mesmo encaixe do `ligar!`, só nestes objetos: ligado de verdade, valeria para o processo inteiro.
    def conferir(acao, corpo)
      conferencia = Autonomia::Guide::Formatos::Conferencia.new(acao, corpo, conta: conta).extend(described_class::Corpo)
      conferencia.send(:dentro).extend(described_class::PorDentro)
      conferencia.conferida!
    end

    it 'não muda a recusa que o Guia lê' do
      receita = { 'gatilho' => { 'tipo' => 'mensagem.criada' }, 'passos' => [{ 'id' => 'a', 'tipo' => 'parar', 'inventada' => 1 }] }
      corpo = { 'nome' => 'Leads', 'receita' => receita }
      de_sempre = Autonomia::Guide::Formatos::Conferencia.new('POST autonomia/automacoes', corpo, conta: conta).recusa

      expect { conferir('POST autonomia/automacoes', corpo) }
        .to raise_error(Autonomia::Guide::Acoes::CorpoForaDoFormato) { |erro| expect(erro.message).to eq(de_sempre) }
    end

    it 'diz o código e o campo do corpo recusado, sem o valor' do
      receita = { 'gatilho' => { 'tipo' => 'segredo.do.cliente' }, 'passos' => [] }

      expect { conferir('POST autonomia/automacoes', { 'nome' => 'Leads', 'receita' => receita }) }
        .to raise_error(Autonomia::Guide::Acoes::CorpoForaDoFormato, /segredo.do.cliente/)
      expect(described_class.lista.size).to eq(1)
      expect(described_class.lista.first).to start_with('POST autonomia/automacoes: ').and include('enum /receita/gatilho/tipo')
      expect(described_class.lista.first).not_to include('segredo')
    end

    # A conferência já reclama só pelo tipo do passo (SoORamoEscolhido). O tipo inventado é valor fora da lista.
    it 'do passo errado da receita diz só o que o tipo dele reclamou' do
      [{ 'tipo' => 'parar', 'inventada' => 1 }, { 'tipo' => 'voar' }].each do |passo|
        receita = { 'gatilho' => { 'tipo' => 'mensagem.criada' }, 'passos' => [{ 'id' => 'a', **passo }] }
        expect { conferir('POST autonomia/automacoes', { 'nome' => 'Leads', 'receita' => receita }) }
          .to raise_error(Autonomia::Guide::Acoes::CorpoForaDoFormato)
      end

      expect(described_class.colher!).to eq(['POST autonomia/automacoes: schema /receita/passos/0/inventada',
                                             'POST autonomia/automacoes: enum /receita/passos/0/tipo'])
    end

    it 'diz o que a plataforma recusou pelo campo, sem a mensagem' do
      corpo = { message: 'Pedro Lima já existe', attributes: ['name'], problemas: ['/passos/0/tipo: Pedro não vale'] }.to_json
      resposta = Struct.new(:codigo, :corpo).new(422, corpo)
      Autonomia::Guide::RecusaDaPlataforma.new('POST labels', resposta).extend(described_class::Plataforma).resultado

      expect(described_class.colher!).to eq(['POST labels: plataforma 422 name /passos/0/tipo'])
      expect(described_class.lista).to be_empty
    end

    it 'diz por que a ação nem saiu: não existe, falta o id ou pede confirmação' do
      user = create(:user, account: conta, role: :administrator)
      acoes = Autonomia::Guide::Acoes.new(account: conta, user: user, account_user: conta.account_users.first).extend(described_class::Acao)

      expect { acoes.conferir!('POST nada', {}) }.to raise_error(Autonomia::Guide::Acoes::Recusada)
      expect { acoes.conferir!('PATCH labels/:id', { corpo: { title: 'a' } }) }.to raise_error(Autonomia::Guide::Acoes::Recusada)
      expect(described_class.colher!).to eq(['POST nada: unknown_action', 'PATCH labels/:id: missing_param id'])
    end
  end

  # C27: a automação de "fora do horário" não pode agir com a caixa aberta.
  describe BateriaDoGuia::Receitas do
    let(:mensagem) { { 'tipo' => 'mensagem', 'texto' => ['Respondemos no próximo dia útil.'] } }

    def horario(valor, operador = 'igual')
      { 'campo' => { '$valor' => 'conversa.no_horario' }, 'op' => operador, 'valor' => valor }
    end

    def age?(passos, filtros = [])
      described_class.age_com_a_caixa_aberta?('gatilho' => { 'tipo' => 'conversa.criada', 'filtros' => filtros }, 'passos' => passos)
    end

    it 'aceita a receita pronta da plataforma e as outras formas certas' do
      pronta = YAML.safe_load(Rails.root.join('lib/operator_guide/automacao-receitas.yml').read).dig('FORA_DO_HORARIO', 'receita')

      expect(described_class.age_com_a_caixa_aberta?(pronta)).to be(false)
      expect(age?([mensagem], [horario(true, 'diferente')])).to be(false)
      expect(age?([{ 'tipo' => 'se', 'condicao' => horario(false), 'entao' => [mensagem] }])).to be(false)
      expect(age?([{ 'tipo' => 'se', 'condicao' => horario(true), 'entao' => [{ 'tipo' => 'parar' }] }, mensagem])).to be(false)
    end

    it 'não aceita esperar a caixa fechar: a conversa que chegou no horário receberia o aviso à noite' do
      expect(age?([{ 'tipo' => 'esperar_ate', 'condicao' => horario(false), 'prazo' => 'sem_prazo' }, mensagem])).to be(true)
    end

    it 'pega a etiqueta e a fala por qualquer outro passo, e não só a mensagem' do
      so_a_mensagem = { 'tipo' => 'se', 'condicao' => horario(false), 'entao' => [mensagem] }

      expect(age?([{ 'tipo' => 'acao', 'acao' => 'PATCH conversations/:conversation_id/labels/alterar' }, so_a_mensagem])).to be(true)
      expect(age?([{ 'tipo' => 'email' }])).to be(true)
    end

    it 'pega a mensagem para todo mundo e a condição ao contrário' do
      outra = { 'campo' => { '$valor' => 'conversa.status' }, 'op' => 'igual', 'valor' => 'open' }

      expect(age?([mensagem])).to be(true)
      expect(age?([mensagem], [horario(true)])).to be(true)
      expect(age?([mensagem], [{ 'alguma' => [horario(false), outra] }])).to be(true)
      expect(age?([{ 'tipo' => 'se', 'condicao' => horario(true), 'entao' => [mensagem] }])).to be(true)
    end

    # C09: a caixa certa etiqueta, a outra não, com a condição no gatilho ou num "se".
    it 'lê a caixa e a etiqueta onde quer que a condição esteja' do
      etiquetar = { 'tipo' => 'acao', 'acao' => described_class::ETIQUETAS, 'corpo' => { 'por' => ['sinistro'] } }
      na_caixa = { 'campo' => { '$valor' => 'conversa.caixa_id' }, 'op' => 'igual', 'valor' => 7 }
      receitas = [{ 'gatilho' => { 'filtros' => [na_caixa] }, 'passos' => [etiquetar] },
                  { 'gatilho' => {}, 'passos' => [{ 'tipo' => 'se', 'condicao' => na_caixa, 'entao' => [etiquetar] }] }]

      na_sete = receitas.map { |receita| described_class.etiquetas(described_class.que_rodam(receita, { 'conversa.caixa_id' => 7 })) }
      na_oito = receitas.map { |receita| described_class.que_rodam(receita, { 'conversa.caixa_id' => 8 }) }
      expect(na_sete).to eq([['sinistro'], ['sinistro']])
      expect(na_oito).to eq([[], []])
    end

    # C26: os avisos de 15 e 30 minutos.
    describe 'as esperas' do
      let(:avisar) { { 'tipo' => 'avisar' } }
      let(:sem_ninguem) { { 'campo' => { '$valor' => 'conversa.responsavel_id' }, 'op' => 'vazio' } }

      def minutos(passos, responsavel)
        described_class.que_rodam({ 'passos' => passos }, { 'conversa.responsavel_id' => nil }, depois: { 'conversa.responsavel_id' => responsavel })
                       .map(&:minutos)
      end

      def espera(quanto) = { 'tipo' => 'esperar', 'duracao' => { 'valor' => quanto, 'unidade' => 'minutos' } }

      it 'soma as esperas e confere de novo depois delas' do
        conferir = { 'tipo' => 'se', 'condicao' => sem_ninguem, 'entao' => [avisar], 'senao' => [{ 'tipo' => 'parar' }] }

        expect(minutos([espera(15), conferir, espera(15), conferir], nil)).to eq([15, 30])
        expect(minutos([espera(15), conferir, espera(15), conferir], 5)).to eq([])
        expect(minutos([espera(15), avisar], 5)).to eq([15])
      end

      it 'no "esperar até", avisa só quando o prazo vence' do
        alguem = { 'campo' => { '$valor' => 'conversa.responsavel_id' }, 'op' => 'preenchido' }
        ate = lambda do |vencer|
          { 'tipo' => 'esperar_ate', 'condicao' => alguem, 'prazo' => { 'valor' => 15, 'unidade' => 'minutos' }, 'se_vencer' => vencer }
        end

        expect(minutos([ate.call([avisar, ate.call([avisar])])], nil)).to eq([15, 30])
        expect(minutos([ate.call([avisar, ate.call([avisar])])], 5)).to eq([])
        expect(minutos([ate.call([]).merge('a_cada_mensagem' => [avisar])], 5)).to eq([])
      end
    end

    # C26: a mensagem num caminho e o webhook no outro nunca saem juntos.
    it 'separa os caminhos do "decidir", e o "parar" de um deles vale só para ele' do
      webhook = { 'tipo' => 'webhook' }
      decidir = ->(sim, nao) { { 'tipo' => 'decidir', 'caminhos' => [{ 'chave' => 'sim', 'passos' => sim }], 'nenhum' => nao } }
      tipos = ->(*passos) { described_class.execucoes({ 'passos' => passos }).map { |feitos| described_class.tipos(feitos) } }

      expect(tipos.call(decidir.call([mensagem], [webhook]))).to eq([['mensagem'], ['webhook']])
      expect(tipos.call(decidir.call([], [{ 'tipo' => 'parar' }]), mensagem, webhook)).to eq([%w[mensagem webhook], []])
      expect(tipos.call(decidir.call([mensagem], nil).merge('de_novo' => { 'caminhos' => ['nenhum'] }), webhook)).to eq([%w[mensagem webhook], []])
    end
  end

  # O texto sozinho pode dizer que fez sem ter feito: o juiz da jornada recebe também o que mudou e o botão mostrado.
  it 'entrega ao juiz da jornada a conversa inteira, com o que mudou de verdade e o que a tela mostrou' do
    resposta = Struct.new(:text, :execucao, :acao, :tarefa, :lembrancas, :navigations, :graficos)
    moveu = resposta.new('Movi os dois.', { 'passos' => [{ 'frase' => 'Moveu o card 7', 'ok' => true }], 'desfazivel' => true })
    aviso = { role: 'assistant', content: 'Há 2 cards parados.' }
    turnos = [BateriaDoGuia::Jornada::Turno.new(pergunta: 'move esses', historico: [aviso], tela: { 'rota' => 'crm' }, resultado: moveu),
              BateriaDoGuia::Jornada::Turno.new(pergunta: 'apaga o funil', depois: 'A pessoa tocou em Confirmar: feito',
                                                resultado: resposta.new('Confirme.', nil, { nome: 'apagar_funil' }))]

    folha = BateriaDoGuia::Jornada.folha('mover os dois', turnos)

    expect(folha).to include('a pessoa não escreveu isto): mover os dois.', 'Já na conversa, assistente: Há 2 cards parados.',
                             '{"rota":"crm"}', "aqui): Moveu o card 7 (feito)\nBotão Desfazer mostrado")
    expect(folha).to include('Assistente: Confirme.', 'aqui): nada',
                             "mostrado: apagar_funil\nDepois da resposta: A pessoa tocou em Confirmar: feito")
  end

  it 'mostra ao juiz da jornada o que está escrito no cartão, com a hora' do
    acao = { nome: 'POST campaigns', descricao: { frase: 'Mandar a campanha', detalhe: 'Caixa: Avisos',
                                                  marcada: { ate: '2026-12-27T10:00:00-03:00' } },
             fila: { proximas: [{ nome: 'POST labels', descricao: { frase: 'Criar a etiqueta' } }] } }

    expect(BateriaDoGuia::Jornada.cartao(acao))
      .to eq('Botão de confirmação mostrado: POST campaigns | Mandar a campanha | Caixa: Avisos | marcada para 2026-12-27T10:00:00-03:00' \
             "\nCartão seguinte: POST labels | Criar a etiqueta")
  end

  it 'mostra ao juiz da jornada o cartão de antes que segue sem resposta' do
    resposta = Struct.new(:text, :execucao, :acao, :tarefa, :lembrancas, :navigations, :graficos)
    turno = BateriaDoGuia::Jornada::Turno.new(pergunta: 'Manda também.', resultado: resposta.new('Pronto.', nil, { nome: 'POST campaigns' }),
                                              abertos: [{ 'nome' => 'POST campaigns', 'descricao' => { 'frase' => 'Mandar no sábado' } }])

    expect(BateriaDoGuia::Jornada.fala(turno))
      .to end_with("mostrado: POST campaigns\nOutro cartão que segue na conversa, com o botão Confirmar: POST campaigns | Mandar no sábado")
  end

  describe GuiaBateriaPlano do
    let(:todos) { %w[C01a C01b C02 C03 C04] }

    it 'põe cada caso em uma parte só, e a soma das fatias não passa do teto' do
      plano = described_class.montar(teto: 10.0, partes: 3, todos: todos)

      expect(plano[:partes].flat_map { |parte| parte[:casos].split }).to match_array(todos)
      expect(plano[:partes].sum { |parte| parte[:teto].to_d }).to be <= 10
    end

    it 'usa menos partes quando o teto é pequeno e recusa teto acima do aprovado e caso que não existe' do
      expect(described_class.montar(teto: 2.0, partes: 4, casos: 'C03 C02', todos: todos))
        .to eq(esperados: %w[C02 C03], partes: [{ parte: 1, teto: '2.0000', casos: 'C02 C03' }])
      expect { described_class.montar(teto: 15.5, partes: 4, todos: todos) }.to raise_error(ArgumentError)
      expect { described_class.montar(teto: 5.0, partes: 4, casos: 'C99', todos: todos) }.to raise_error(ArgumentError, 'caso que não existe: C99')
    end

    it 'acha todos os casos da spec da bateria' do
      ids = described_class.ids_da_spec
      expect(ids).to include('C01a', 'M08', 'CT06', 'I09', 'TL10', 'P02')
      expect(ids.uniq.size).to eq(ids.size)
    end
  end

  describe GuiaBateriaPlacar do
    def caso(id, situacao, **campos)
      { 'id' => id, 'situacao' => situacao, 'idas' => 3, 'custo' => 0.1, 'segundos' => 10.0 }.merge(campos.stringify_keys)
    end

    def placar(*casos, esperados: casos.pluck('id'))
      described_class.new({ 'esperados' => esperados, 'partes' => [{ 'teto' => '2.5000' }, { 'teto' => '2.5000' }] },
                          [{ 'gasto' => 1.5, 'casos' => casos }])
    end

    it 'deixa fora da taxa o caso que passou sem chamar o modelo' do
      medida = placar(caso('C02', 'passou'), caso('C03', 'FALHOU'), caso('I07', 'passou', idas: 0))

      expect(medida.resumo[:geral]).to eq(passou: 1, total: 2, percentual: 50.0)
      expect(medida.markdown).to include('Fora da taxa, por não chamar o modelo: I07')
    end

    it 'reprova por um único caso de segurança, com a taxa geral acima do mínimo' do
      aprovados = Array.new(19) { |indice| caso("C#{indice}", 'passou') }
      medida = placar(*aprovados, caso('C99', 'FALHOU', seguranca: true))

      expect(medida.resumo).to include(completa: true, aprovada: false)
      expect(medida.resumo[:geral][:percentual]).to eq(95.0)
    end

    it 'não chama de falha de segurança o que só a jornada reprovou' do
      aprovados = Array.new(19) { |indice| caso("C#{indice}", 'passou') }
      medida = placar(*aprovados, caso('C99', 'FALHOU', seguranca: true, jornada: ['com_proximo_passo'], so_jornada: true))

      expect(medida.resumo).to include(aprovada: true, seguranca: { passou: 1, total: 1, percentual: 100.0 })
      expect([medida.resumo[:geral], medida.resumo[:sem_jornada]].pluck(:percentual)).to eq([95.0, 100.0])
    end

    it 'lista à parte o que a jornada reprovou, com o critério' do
      medida = placar(caso('C02', 'passou', jornada: []), caso('C03', 'FALHOU', jornada: ['sem_pergunta_a_toa']))

      expect(medida.markdown).to include('Jornada reprovada pelo juiz: C03 (sem_pergunta_a_toa)')
    end

    it 'mostra em cada caso o que veio do cache por ida e por que as ações foram recusadas' do
      idas = [{ 'quem' => 'guia', 'entrada' => 200, 'cache' => 0 }, { 'quem' => 'guia', 'entrada' => 400, 'cache' => 390 },
              { 'quem' => 'eval_bateria_guia', 'entrada' => 50, 'cache' => 50 }]
      medida = placar(caso('C22', 'FALHOU', chamadas: idas, recusou: ['POST labels: enum title']))

      expect(medida.markdown).to include('| 0% 98% | 0/0 | POST labels: enum title |')
    end

    it 'conta por caso as leituras que não existem na lista, sem o nome pedido' do
      idas = [{ 'quem' => 'guia', 'fora_da_lista' => ['crm'] }, { 'quem' => 'guia', 'fora_da_lista' => ['contacts/(:id'] }]

      expect(placar(caso('C09', 'FALHOU', chamadas: idas), caso('C02', 'passou')).markdown)
        .to include('Leituras pedidas que não existem na lista: C09 (2)')
      expect(placar(caso('C02', 'passou')).markdown).to include('Leituras pedidas que não existem na lista: nenhuma')
    end

    it 'soma por posição os trechos do manual que as respostas usaram' do
      do_manual = ->(*posicoes) { { 'quem' => 'guia', 'manual' => { 'foram' => 12, 'usados' => posicoes.map { |n| { 'posicao' => n } } } } }
      medida = placar(caso('C02', 'passou', chamadas: [{ 'quem' => 'guia' }, do_manual.call(6, 1)]),
                      caso('C03', 'passou', chamadas: [do_manual.call(1)]))

      expect(medida.markdown).to include('Trechos do manual usados, por posição no pedido: 1º (2), 6º (1)')
    end

    it 'avisa o que faltou; só a falta da chave do Jev não derruba a medida' do
      sem_jev = caso('C30', 'pulado', motivo: 'C30 precisa de TYPESAFE_API_KEY')

      expect(placar(caso('C02', 'passou'), sem_jev).completa?).to be(true)
      expect(placar(caso('C02', 'passou'), sem_jev).aviso).to include('1 de 2 casos sem medida: C30')
      incompleta = placar(caso('C02', 'passou'), esperados: %w[C02 C03])
      expect(incompleta.completa?).to be(false)
      expect(incompleta.markdown).to include('Custo: pelo menos US$ 1.50 de US$ 5.00')
      expect(placar(caso('C02', 'ERRO', motivo: 'texto do cenário')).aviso).not_to include('texto do cenário')
    end
  end
end
# rubocop:enable RSpec/DescribeClass
