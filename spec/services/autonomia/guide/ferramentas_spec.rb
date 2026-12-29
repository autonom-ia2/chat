require 'rails_helper'

# As quatro ferramentas do Guia (#568, #590, #617), contra a aplicação de verdade.
#
# Nada aqui dubla a pilha: a leitura passa por rota, autenticação, controller e
# Pundit, a ação passa por `Acoes`, e a Central de Ajuda passa pelos mesmos
# filtros de papel e recurso que a tela usa. É o que sustenta o critério do
# Rodrigo — o que a pessoa vê na tela, a IA vê; o que ela não pode fazer, a IA
# não faz. São classes irmãs, e o que importa é o conjunto: com a mesma pessoa
# e o mesmo contexto. Separar em arquivos duplicaria o cenário inteiro para
# testar uma fração dele.
# rubocop:disable RSpec/DescribeClass
RSpec.describe 'Ferramentas do Guia' do
  let(:conta_e_admin) { create_account_and_user }
  let(:conta) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:agente) do
    Autonomia::Agents::Agent.create!(
      account: conta, name: 'Guia', agent_type: 'custom', status: :active, enabled: false,
      instruction: 'Guia.', config: { 'with_knowledge' => false }
    )
  end
  let(:operador) { Autonomia::Guide::Contexto.new(account: conta, user: admin) }
  let(:portal_central) { create(:portal, slug: 'plataforma', account: conta) }

  def ler(params, quem: operador)
    Autonomia::Agents::Tools::Native::GuiaLeitura.new(agent: agente, params: params, operador: quem).call
  end

  def propor(params, quem: operador)
    Autonomia::Agents::Tools::Native::GuiaAcao.new(agent: agente, params: params, operador: quem).call
  end

  def executar(params, quem: operador)
    Autonomia::Agents::Tools::Native::GuiaExecucao.new(agent: agente, params: params, operador: quem).call
  end

  def ler_central(params, quem: operador)
    Autonomia::Agents::Tools::Native::GuiaCentral.new(agent: agente, params: params, operador: quem).call
  end

  # `central` carrega o que a meta tem além do id — hoje só `publico` e
  # `requer` — para o helper não crescer um parâmetro por chave nova.
  def artigo_central(id:, titulo:, descricao: 'Como fazer.', conteudo: 'Passo 1. Passo 2.', central: {})
    create(:article, account: conta, portal: portal_central, slug: "plataforma-#{id.tr('.', '-')}",
                     title: titulo, description: descricao, content: conteudo, status: :published,
                     meta: { 'central' => { 'id' => id }.merge(central) })
  end

  describe 'ler_da_conta' do
    it 'lê o que existe na conta de quem está perguntando' do
      create_crm_inbox(account: conta, name: 'Comercial', members: [admin])

      expect(ler({ 'recurso' => 'inboxes' })).to include('Comercial')
    end

    it 'preenche o :id da rota a partir do JSON que o modelo escreveu' do
      contato = conta.contacts.create!(name: 'Fulano de Tal')

      resposta = ler({ 'recurso' => 'contacts/:id', 'parametros_json' => { id: contato.id }.to_json })

      expect(resposta).to include('Fulano de Tal')
    end

    # JSON quebrado é coisa de modelo, não de usuário: não pode derrubar o turno.
    # A `Consulta` recusa pedindo o id, e o modelo lê isso e pergunta à pessoa.
    it 'não quebra com JSON malformado vindo do modelo' do
      expect(ler({ 'recurso' => 'contacts/:id', 'parametros_json' => '{id: sem aspas' }))
        .to include('preciso saber qual id')
    end

    it 'recusa recurso fora do catálogo em vez de tentar adivinhar' do
      expect(ler({ 'recurso' => 'admin/users' })).to include('Não sei consultar isso')
    end

    # #593 — o portão aceita a resposta que se apoia na conta. Leitura recusada
    # ou que falhou não é apoio de nada.
    it 'marca que leu a conta só quando a leitura trouxe dados', :aggregate_failures do
      ler({ 'recurso' => 'admin/users' })
      expect(operador.leu_a_conta?).to be(false)

      ler({ 'recurso' => 'labels' })
      expect(operador.leu_a_conta?).to be(true)
    end

    # Testar e playground não têm ninguém logado. Sem saber de quem é a
    # permissão, a ferramenta não inventa uma: recusa com frase que o modelo lê.
    it 'recusa sem derrubar o turno quando não há operador' do
      resposta = ler({ 'recurso' => 'inboxes' }, quem: nil)

      expect(resposta).to include('não sei quem está perguntando')
    end

    # O que destrava a lista longa: pedindo poucos campos, cabem muito mais
    # itens na mesma resposta. É a alternativa a eu adivinhar o que cortar.
    it 'devolve só os campos pedidos, e por isso cabe muito mais item', :aggregate_failures do
      12.times { |i| create_crm_inbox(account: conta, name: "Caixa #{i}", members: [admin]) }

      cheia = ler({ 'recurso' => 'inboxes' })
      enxuta = ler({ 'recurso' => 'inboxes', 'campos' => %w[id name] })

      expect(enxuta).to include('Caixa 0', 'Caixa 11')
      expect(enxuta.length).to be < cheia.length
      # Pediu id e name: o resto não vem, nem o que "identificaria".
      expect(enxuta).not_to include('channel_type')
    end

    # Sem o catálogo de campos o modelo não teria como saber o que pedir na
    # rodada seguinte — e a esteira voltaria pela porta dos fundos, comigo
    # adivinhando os campos certos para 270 recursos.
    it 'diz quais campos o recurso tem, para a próxima leitura ser dirigida' do
      create_crm_inbox(account: conta, name: 'Comercial', members: [admin])

      expect(ler({ 'recurso' => 'inboxes' })).to include('campos disponíveis neste recurso')
    end

    # O teto existe porque a saída de ferramenta é cortada em 8.000 pelo `Bound`,
    # e corte cego parte JSON no meio.
    it 'cabe no teto de saída de uma ferramenta' do
      40.times { |i| create_crm_inbox(account: conta, name: "Caixa #{i}", members: [admin]) }

      expect(ler({ 'recurso' => 'inboxes' }).length)
        .to be <= Autonomia::Agents::Tools::Native::GuiaLeitura::TETO
    end
  end

  describe 'executar_acao' do
    let(:pedido) do
      { 'acao' => 'POST labels', 'descricao' => 'Criei a etiqueta Urgente.',
        'corpo_json' => { title: 'urgente' }.to_json }
    end

    # #855: o Guia faz, sem esperar clique — e tudo fica anotado para desfazer.
    it 'faz na hora e anota para desfazer', :aggregate_failures do
      expect { executar(pedido) }.to change(conta.labels, :count).by(1)

      expect(operador.execucao.passos.first).to include('frase' => 'Criei a etiqueta Urgente.', 'ok' => true)
      expect(operador.execucao.mudancas.map(&:record_type)).to include('Label')
    end

    # O pedido real da conta 18 (02/10/2026) tinha várias etapas, e a segunda
    # usava o id da primeira. O retorno do passo conta como leitura.
    it 'encadeia passos: o id criado num passo serve para o seguinte', :aggregate_failures do
      resposta = executar(pedido)
      id = conta.labels.find_by(title: 'urgente').id

      expect(resposta).to include(id.to_s)
      executar({ 'acao' => 'PATCH labels/:id', 'descricao' => 'Renomeei para Prioridade.',
                 'caminho_json' => { id: id.to_s }.to_json, 'corpo_json' => { title: 'prioridade' }.to_json })

      expect(conta.labels.find(id).title).to eq('prioridade')
      expect(operador.execucao.passos.size).to eq(2)
    end

    it 'deixa a pessoa desfazer o turno inteiro' do
      executar(pedido)

      expect do
        Autonomia::Guide::Desfazer.new(execucao: operador.execucao, user: admin).perform
      end.to change(conta.labels, :count).by(-1)
    end

    # #4085 (Rodrigo, 25/12/2026): o pedido da pessoa já é a autorização, com ou sem volta.
    describe 'o que não tem desfazer' do
      let(:vip) { conta.labels.create!(title: 'vip') }
      let(:campanha) do
        create_labelled_contact(account: conta, label: vip, name: 'Ana', phone_number: '+5511911110001')
        { title: 'Natal', message: 'Oi!', inbox_id: create(:channel_sms, account: conta).inbox.id,
          scheduled_at: 1.day.from_now.iso8601, audience: [{ type: 'Label', id: vip.id }] }
      end

      def mandar(corpo)
        operador.lido([{ id: campanha[:inbox_id] }, { id: vip.id }].to_json)
        executar({ 'acao' => 'POST campaigns', 'descricao' => 'Agendei a campanha.', 'corpo_json' => corpo.to_json })
      end

      it 'faz na hora, sem cartão, e avisa o modelo que não volta', :aggregate_failures do
        resposta = mandar(campanha)

        expect(conta.campaigns.sole.title).to eq('Natal')
        expect(resposta).to start_with('Feito.').and end_with('Isto não tem desfazer: não diga que dá para desfazer.')
        expect(operador.proposta).to be_nil
      end

      # Desfazer só a parte daqui apagaria a campanha que o cliente já recebeu.
      it 'anota o passo, e nenhuma mudança para desfazer', :aggregate_failures do
        mandar(campanha)

        expect(operador.execucao.reload.passos.first).to include('frase' => 'Agendei a campanha.', 'ok' => true, 'sem_volta' => true)
        expect(operador.execucao.mudancas).to be_empty
        expect(operador.execucao).not_to be_desfazivel
      end

      it 'o que tem desfazer não leva o aviso' do
        expect(executar(pedido)).not_to include('não tem desfazer')
      end

      it 'campanha sem público não sai: diz o que falta, para o modelo perguntar', :aggregate_failures do
        resposta = mandar(campanha.except(:audience))

        expect(resposta).to start_with("Não executei: #{I18n.t('autonomia.guide.campanha.falta_o_publico')}")
        expect(conta.campaigns.count).to eq(0)
        expect(operador.execucao).to be_nil
      end

      it 'campanha com uma hora que já passou não sai agora: pergunta outra', :aggregate_failures do
        resposta = mandar(campanha.merge(scheduled_at: 2.hours.ago.iso8601))

        expect(resposta).to start_with("Não executei: #{I18n.t('autonomia.guide.campanha.conserto.hora.falta')}")
        expect(conta.campaigns.count).to eq(0)
      end

      it 'exclui o contato que a pessoa pediu para excluir', :aggregate_failures do
        contato = create(:contact, account: conta, name: 'Beto')
        operador.lido({ id: contato.id }.to_json)

        executar({ 'acao' => 'DELETE contacts/:id', 'descricao' => 'Excluí o Beto.', 'caminho_json' => { id: contato.id }.to_json })

        expect(Contact.exists?(contato.id)).to be(false)
      end

      it 'leva à tela o que pede a mão da pessoa', :aggregate_failures do
        resposta = executar({ 'acao' => 'POST contacts/import', 'descricao' => 'Trouxe a planilha.' })

        expect(resposta).to eq(I18n.t('autonomia.guide.by_hand.planilha'))
        expect(operador.execucao).to be_nil
      end
    end

    # #3117: o Guia não recusa pelo papel. O que o perfil não alcança, a plataforma nega, e a ferramenta repassa.
    it 'para quem não administra, repassa a negativa da plataforma e não muda nada', :aggregate_failures do
      agente_comum, = create_crm_agent(account: conta)
      comum = Autonomia::Guide::Contexto.new(account: conta, user: agente_comum)

      resposta = nil
      expect { resposta = executar(pedido, quem: comum) }.not_to change(conta.labels, :count)
      expect(resposta).to include(I18n.t('autonomia.guide.not_permitted'))
    end

    it 'não aponta para registro que não leu', :aggregate_failures do
      resposta = executar({ 'acao' => 'PATCH labels/:id', 'descricao' => 'Renomeei.',
                            'caminho_json' => { id: '999' }.to_json })

      expect(resposta).to include('Não executei')
      expect(operador.execucao).to be_nil
    end
  end

  describe 'propor_acao' do
    # Corpo completo: desde a #900 a conferência recusa a campanha sem caixa
    # nem mensagem antes de chegar à tela — a plataforma recusaria no clique.
    let(:pedido) do
      caixa = create_crm_inbox(account: conta, name: 'Campanhas')
      { 'acao' => 'POST campaigns', 'descricao' => 'Disparar a campanha Boas-vindas.',
        'corpo_json' => { title: 'Boas-vindas', message: 'Olá!', inbox_id: caixa.id }.to_json }
    end

    # A ideia do Guia: a ferramenta PREPARA; quem grava é o endpoint do toque, noutro request.
    it 'não toca no banco: prepara e espera o toque', :aggregate_failures do
      expect { propor(pedido) }.not_to change(conta.campaigns, :count)
      expect(propor(pedido)).to include('A ideia está na tela', 'Nada foi feito ainda.')
    end

    it 'deixa a ideia pronta para a tela mostrar os botões', :aggregate_failures do
      propor(pedido)

      expect(operador.proposta[:nome]).to eq('POST campaigns')
      expect(operador.proposta[:descricao][:frase]).to eq(I18n.t('autonomia.guide.campanha.frase.agora', nome: 'Boas-vindas'))
      expect(operador.proposta[:descricao][:detalhe]).to include('Campanhas')
    end

    # #4085: antes a segunda apagava a primeira, calada.
    it 'com duas, diz ao modelo que a tela mostra uma de cada vez', :aggregate_failures do
      vip = conta.labels.create!(title: 'vip')
      create_labelled_contact(account: conta, label: vip, name: 'Ana', phone_number: '+5511911110001')
      para_vip = lambda do |titulo|
        corpo = JSON.parse(pedido['corpo_json']).merge('title' => titulo, 'audience' => [{ 'type' => 'Label', 'id' => vip.id }])
        propor(pedido.merge('corpo_json' => corpo.to_json))
      end

      expect(para_vip.call('Boas-vindas')).not_to include('uma de cada vez')
      expect(para_vip.call('Natal')).to include('São 2 ideias neste turno', 'uma de cada vez')
      expect(operador.proposta[:descricao][:campanha]).to eq('Boas-vindas')
      expect(operador.proposta[:fila][:proximas].first[:descricao][:campanha]).to eq('Natal')
    end

    it 'com algo faltando na campanha, diz o que é' do
      sem_publico = JSON.parse(pedido['corpo_json']).merge('audience' => [])

      expect(propor(pedido.merge('corpo_json' => sem_publico.to_json)))
        .to include("Ainda falta algo nela (#{I18n.t('autonomia.guide.campanha.falta_o_publico')})")
    end

    # #4085: o cartão é da ideia do Guia, tenha ela volta ou não.
    it 'aceita também a ideia que tem desfazer', :aggregate_failures do
      propor({ 'acao' => 'POST labels', 'descricao' => 'Criar a etiqueta.', 'corpo_json' => '{"title":"x"}' })

      expect(operador.proposta[:nome]).to eq('POST labels')
      expect(conta.labels.count).to eq(0)
    end

    # Sem frase não há confirmação informada, e cair no verbo com a rota traria
    # "POST labels" de volta para a tela de quem usa o produto.
    it 'recusa quando não veio a frase que a pessoa vai ler', :aggregate_failures do
      resposta = propor(pedido.merge('descricao' => ''))

      expect(operador.proposta).to be_nil
      expect(resposta).to be_present
    end

    # #3117: quem não administra também recebe o cartão; quem decide é a plataforma, no clique, com o token dele.
    it 'prepara a mudança para quem não administra, sem tocar no banco', :aggregate_failures do
      agente_comum, = create_crm_agent(account: conta)
      comum = Autonomia::Guide::Contexto.new(account: conta, user: agente_comum)

      propor(pedido, quem: comum)

      expect(comum.proposta[:nome]).to eq('POST campaigns')
      expect(conta.campaigns.count).to eq(0)
    end

    # O catálogo de escrita tem 16.245 caracteres e não cabe no prompt de toda
    # pergunta. Ele chega aqui, no momento em que faz falta.
    it 'diz quais ações existem para o recurso quando o modelo erra o nome' do
      resposta = propor(pedido.merge('acao' => 'PUT campaigns/:id/arquivar'))

      expect(resposta).to include('POST campaigns')
    end

    it 'recusa sem derrubar o turno quando não há operador' do
      expect(propor(pedido, quem: nil)).to include('não sei quem está pedindo')
    end

    # #593 — "apaga a caixa do instagram": o nome se resolve LENDO a conta, e o
    # id da proposta tem que ser o que a leitura trouxe.
    describe 'apagar pelo nome' do
      let!(:caixa) { create_crm_inbox(account: conta, name: 'Instagram Loja', members: [admin]) }
      let(:apagar) do
        { 'acao' => 'DELETE inboxes/:id', 'descricao' => 'Apagar a caixa Instagram Loja.',
          'caminho_json' => { id: caixa.id }.to_json }
      end

      it 'propõe com o id que a leitura trouxe, sem apagar nada', :aggregate_failures do
        ler({ 'recurso' => 'inboxes', 'campos' => %w[id name] })

        propor(apagar)

        expect(operador.proposta[:nome]).to eq('DELETE inboxes/:id')
        expect(operador.proposta[:dados][:caminho]).to eq(id: caixa.id)
        expect(conta.inboxes.exists?(caixa.id)).to be(true)
      end

      it 'não propõe com id que nenhuma leitura trouxe', :aggregate_failures do
        resposta = propor(apagar)

        expect(operador.proposta).to be_nil
        expect(resposta).to include('não veio de nenhuma leitura')
      end
    end
  end

  describe 'mostrar_tela' do
    def mostrar(params, quem: operador)
      Autonomia::Agents::Tools::Native::GuiaTela.new(agent: agente, params: params, operador: quem).call
    end

    let(:caixa) { create_crm_inbox(account: conta, name: 'Sinistros', members: [admin]) }

    def caixa_da_leitura(quem: operador)
      caixa
      ler({ 'recurso' => 'inboxes', 'campos' => %w[id name] }, quem: quem)
      mostrar({ 'tela' => 'settings_inbox_show',
                'parametros_json' => { inboxId: caixa.id, tab: 'business-hours' }.to_json }, quem: quem)
    end

    it 'deixa o botão pronto com a tela de uma caixa e o id que leu', :aggregate_failures do
      caixa_da_leitura

      expect(operador.tela[:route_name]).to eq('settings_inbox_show')
      expect(operador.tela[:params]).to eq('inboxId' => caixa.id.to_s, 'tab' => 'business-hours')
    end

    # "abre a conversa 999": o número veio da pessoa, não da conta.
    it 'não monta botão para id que nenhuma leitura trouxe', :aggregate_failures do
      resposta = mostrar({ 'tela' => 'inbox_conversation', 'parametros_json' => { conversation_id: 999 }.to_json })

      expect(operador.tela).to be_nil
      expect(resposta).to include('não veio de nenhuma leitura')
    end

    # A regra do painel: a tela abre se a pessoa tem um dos papéis dela.
    it 'não monta botão de tela que o perfil de quem pergunta não abre', :aggregate_failures do
      agente_comum, = create_crm_agent(account: conta)
      caixa.add_members([agente_comum.id])
      comum = Autonomia::Guide::Contexto.new(account: conta, user: agente_comum)

      resposta = caixa_da_leitura(quem: comum)

      expect(comum.tela).to be_nil
      expect(resposta).to include('não abre para o perfil')
    end

    # A recusa volta PARA O MODELO, que lê a conta ou pergunta qual caixa.
    it 'diz ao modelo o que falta em vez de montar botão morto', :aggregate_failures do
      resposta = mostrar({ 'tela' => 'settings_inbox_show' })

      expect(operador.tela).to be_nil
      expect(resposta).to include('inboxId')
    end

    it 'não quebra com JSON malformado vindo do modelo' do
      expect(mostrar({ 'tela' => 'settings_inbox_show', 'parametros_json' => '{inboxId: 7' })).to include('inboxId')
    end

    it 'recusa sem derrubar o turno quando não há operador' do
      expect(mostrar({ 'tela' => 'labels_list' }, quem: nil)).to include('não sei quem está perguntando')
    end

    # #636 — pergunta com várias partes chama `mostrar_tela` mais de uma vez, e
    # cada chamada tem que ganhar o próprio botão.
    it 'empilha uma tela por chamada, na ordem em que o modelo chamou', :aggregate_failures do
      mostrar({ 'tela' => 'labels_list' })
      mostrar({ 'tela' => 'settings_inbox_new' })

      expect(operador.telas.map { |t| t[:route_name] }).to eq(%w[labels_list settings_inbox_new])
    end

    # Correção #636 (24/09/2026): o mapa é gerado sem acento e o título do fluxo descreve uma AÇÃO,
    # não a tela — "Criar contato" apareceu numa pergunta de IMPORTAR contatos. Agora o rótulo vem
    # de um parâmetro opcional que o PRÓPRIO MODELO manda, nunca do mapa.
    it 'usa o rótulo que o modelo mandou, limpo e cortado em 40 caracteres', :aggregate_failures do
      mostrar({ 'tela' => 'labels_list', 'rotulo' => '  Etiquetas do WhatsApp Business Oficial e tal  ' })

      expect(operador.tela[:rotulo]).to eq('Etiquetas do WhatsApp Business Oficial e')
      expect(operador.tela[:rotulo].length).to eq(40)
    end

    # Quebra de linha e espaço repetido — o modelo às vezes manda assim — viram
    # um espaço só, não vazam pro botão.
    it 'troca quebra de linha e espaço repetido por um espaço só' do
      mostrar({ 'tela' => 'labels_list', 'rotulo' => "Etiquetas\n  do   WhatsApp" })

      expect(operador.tela[:rotulo]).to eq('Etiquetas do WhatsApp')
    end

    it 'sem rótulo do modelo, o botão fica sem nome' do
      mostrar({ 'tela' => 'labels_list' })

      expect(operador.tela[:rotulo]).to be_nil
    end

    # Revisão #637 do PR: antes disto a ferramenta dizia "Pronto" mesmo quando
    # `Contexto` descartava a tela — repetida ou além da 5ª —, e o modelo achava
    # que o botão existia quando não existia nenhum novo.
    it 'avisa o modelo em vez de dizer "Pronto" quando a tela é repetida', :aggregate_failures do
      mostrar({ 'tela' => 'labels_list' })
      resposta = mostrar({ 'tela' => 'labels_list' })

      expect(operador.telas.size).to eq(1)
      expect(resposta).not_to include('Pronto')
      expect(resposta).to include('já tem botão')
    end

    it 'avisa o modelo em vez de dizer "Pronto" depois da 5ª tela', :aggregate_failures do
      %w[labels_list settings_inbox_new first_steps home contacts_dashboard_index].each do |tela|
        mostrar({ 'tela' => tela })
      end
      resposta = mostrar({ 'tela' => 'custom_roles_list' })

      expect(operador.telas.size).to eq(5)
      expect(resposta).not_to include('Pronto')
      expect(resposta).to include('cinco vezes')
    end
  end

  describe 'ler_da_central' do
    it 'devolve título, ref e o corpo do artigo, pela referência' do
      artigo_central(id: '02.04', titulo: 'Conectar o WhatsApp', conteudo: 'Vá em Canais e clique em Novo canal.')

      resposta = ler_central({ 'ref' => '02-04' })

      expect(resposta).to include('02-04', 'Conectar o WhatsApp', 'Vá em Canais e clique em Novo canal.')
    end

    # "02-04" (o formato do botão/rota) e "02.04" (o formato do id interno)
    # têm que achar o mesmo artigo.
    it 'aceita a referência nos dois formatos' do
      artigo_central(id: '02.04', titulo: 'Conectar o WhatsApp')

      expect(ler_central({ 'ref' => '02-04' })).to include('Conectar o WhatsApp')
      expect(ler_central({ 'ref' => '02.04' })).to include('Conectar o WhatsApp')
    end

    it 'na busca por termo, devolve a lista de resultados e o corpo do primeiro', :aggregate_failures do
      artigo_central(id: '02.04', titulo: 'Conectar o WhatsApp', descricao: 'Como ligar um canal de WhatsApp.',
                     conteudo: 'Vá em Canais e clique em Novo canal.')

      resposta = ler_central({ 'termo' => 'conectar whatsapp' })

      expect(resposta).to include('02-04', 'Conectar o WhatsApp', 'Vá em Canais e clique em Novo canal.')
    end

    # Achado na bateria real de 24/09/2026: a busca por termo registrava o
    # PRIMEIRO resultado como artigo lido, e o primeiro resultado nem sempre é
    # o artigo certo (ex.: "criar etiqueta" trouxe "Criar e editar uma Macro").
    # A busca por termo é só para o modelo LER a lista; quem escolhe o artigo
    # certo é o modelo, chamando de novo com `ref` — só essa chamada registra.
    it 'não registra o primeiro resultado da busca por termo como artigo lido', :aggregate_failures do
      artigo_central(id: '03.02', titulo: 'Criar uma etiqueta', descricao: 'Como criar etiqueta.')

      ler_central({ 'termo' => 'criar etiqueta' })
      expect(operador.artigos).to eq([])

      ler_central({ 'ref' => '03.02' })
      expect(operador.artigos).to eq([{ ref: '03-02', titulo: 'Criar uma etiqueta' }])
    end

    # O modelo precisa saber, sem ambiguidade, que a busca não achou nada —
    # senão ele responde como se tivesse achado (a mesma lição do #568).
    it 'diz claramente quando o termo não acha nada' do
      expect(ler_central({ 'termo' => 'xurupita completamente inexistente' })).to include('Não encontrei')
    end

    it 'diz claramente quando a referência não existe' do
      expect(ler_central({ 'ref' => '99.99' })).to include('Não encontrei')
    end

    # A mesma regra da tela: artigo de configuração não aparece para quem só atende.
    it 'não traz artigo de administrador para quem só atende' do
      artigo_central(id: '02.05', titulo: 'Configurar faturamento', central: { 'publico' => 'admin' })
      agente_comum, = create_crm_agent(account: conta)
      comum = Autonomia::Guide::Contexto.new(account: conta, user: agente_comum)

      expect(ler_central({ 'ref' => '02-05' }, quem: comum)).to include('Não encontrei')
    end

    it 'não traz artigo cujo recurso está desligado na conta' do
      artigo_central(id: '02.06', titulo: 'Macros da conta', central: { 'requer' => 'macros' })

      expect(ler_central({ 'ref' => '02-06' })).to include('Não encontrei')
    end

    it 'recusa sem derrubar o turno quando não há operador' do
      expect(ler_central({ 'ref' => '02.04' }, quem: nil)).to include('não sei qual é a conta')
    end

    # O botão "ler o artigo completo" (#617) lê daqui. Até a #636, só UM artigo
    # sobrevivia por turno, e o último vencia. Agora `ler_da_central` empilha
    # os artigos numa lista, na ordem de leitura — uma pergunta com várias
    # partes ("como conecto o WhatsApp e como conecto o Instagram") ganha um
    # link por artigo, não só o último.
    it 'guarda os artigos lidos no contexto, na ordem de leitura', :aggregate_failures do
      artigo_central(id: '02.04', titulo: 'Conectar o WhatsApp')
      artigo_central(id: '02.05', titulo: 'Conectar o Instagram')

      ler_central({ 'ref' => '02.04' })
      expect(operador.artigo).to eq(ref: '02-04', titulo: 'Conectar o WhatsApp')

      ler_central({ 'ref' => '02.05' })
      expect(operador.artigos).to eq([{ ref: '02-04', titulo: 'Conectar o WhatsApp' },
                                      { ref: '02-05', titulo: 'Conectar o Instagram' }])
      # O campo singular, mantido para o front antigo durante o deploy (#636),
      # é o PRIMEIRO da lista — não o último como antes.
      expect(operador.artigo).to eq(ref: '02-04', titulo: 'Conectar o WhatsApp')
    end
  end

  # O esquema é montado por `Native::Base` em strict mode. Um esquema inválido
  # não falha aqui: a OpenAI responde 400 na chamada INTEIRA e o Guia fica mudo,
  # em produção, sem erro em log nenhum. Já aconteceu uma vez.
  describe 'o esquema que vai para a OpenAI' do
    [Autonomia::Agents::Tools::Native::GuiaLeitura,
     Autonomia::Agents::Tools::Native::GuiaAcao,
     Autonomia::Agents::Tools::Native::GuiaExecucao,
     Autonomia::Agents::Tools::Native::GuiaTela,
     Autonomia::Agents::Tools::Native::GuiaCentral,
     Autonomia::Agents::Tools::Native::GuiaPagina,
     Autonomia::Agents::Tools::Native::GuiaAnexo,
     Autonomia::Agents::Tools::Native::GuiaRelatorioAtendimento].each do |ferramenta|
      it "de #{ferramenta.slug} é válido em strict mode", :aggregate_failures do
        esquema = ferramenta.openai_schema(nil)
        parametros = esquema[:parameters]

        expect(esquema[:strict]).to be(true)
        expect(parametros[:additionalProperties]).to be(false)
        # Strict exige TODA propriedade em `required`; o opcional se diz pelo tipo.
        expect(parametros[:required]).to match_array(parametros[:properties].keys)
        # Objeto de chaves livres é o que derrubou o Guia em 21/09/2026.
        expect(parametros[:properties].values.map { |p| p['type'] || p[:type] }.flatten)
          .not_to include('object')
      end
    end
  end
end
# rubocop:enable RSpec/DescribeClass
