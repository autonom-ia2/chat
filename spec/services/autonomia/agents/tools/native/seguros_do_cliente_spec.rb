require 'rails_helper'

# #4030 — `seguros_do_cliente` entra no catálogo só com a flag, na conta que tem a carteira, e só no agente da própria
# conta que fala com o cliente. Os dados são fictícios.
RSpec.describe Autonomia::Agents::Tools::Native::SegurosDoCliente, :aggregate_failures do
  let(:account) { com_a_carteira!(conta_da_fase2).tap { |conta| conta.enable_features!(described_class::FLAG) } }
  let(:agent) { ligar_o_seguro_no!(criar_principal(account)) }
  let(:canal) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:conversa) { conversa_na(canal.inbox, source_id: '5511900000031') }
  let(:cpf) { '10020030088' }

  before do
    create(:carteira_apolice, account: account, dono_documento: cpf, numero: 'EX-000111', numero_chave: 'EX000111', placa: 'ABC1D23')
    create(:message, account: account, inbox: canal.inbox, conversation: conversa, message_type: :incoming,
                     content: 'Meu CPF é 100.200.300-88, o da minha esposa é 400.500.600-07')
  end

  def conversa_na(inbox, **vinculo)
    contato = create(:contact, account: account)
    create(:conversation, account: account, inbox: inbox, contact: contato,
                          contact_inbox: create(:contact_inbox, contact: contato, inbox: inbox, **vinculo))
  end

  # Os canais em que a pessoa confirma quem é na conversa (#4147).
  def nos_canais_sem_numero
    caixas = [create(:channel_widget, account: account), create(:channel_email, account: account),
              create(:channel_instagram, account: account)].map(&:inbox)
    caixas << create(:inbox, account: account, channel: create(:channel_instagram_fb_page, account: account))
    caixas.map { |caixa| conversa_na(caixa).tap { |nela| nela.contact.update!(email: "ana#{nela.id}@exemplo.com") } }
  end

  def no_telegram = conversa_na(create(:channel_telegram, account: account).inbox)

  def catalogo(agente = agent)
    Autonomia::Agents::Tools::Registry.for_agent(agente.reload)
  end

  def consultar(conversation = conversa, **params)
    delivery = Autonomia::Agents::Tools::Delivery.new(conversation: conversation, agent_inbox: nil, origin_message_id: 1)
    JSON.parse(described_class.new(agent: agent, params: params.stringify_keys, delivery: delivery).call)
  end

  describe 'quem recebe' do
    it 'só o agente em que a corretora ligou a opção: o que já existia não a ganha com a flag' do
      expect(catalogo(criar_principal(account, nome: 'Outra'))).not_to include(described_class)

      ligar_o_seguro_no!(agent, ligado: false)
      expect(catalogo).not_to include(described_class)
      expect(Autonomia::Agents::RodadasDoTurno.para(agent.reload)[:max_rodadas]).to be < 3
    end

    it 'com a opção, só lendo e sem registrar argumento' do
      expect(catalogo).to include(described_class)
      expect(described_class.escreve?).to be(false)
      expect(described_class.args_para_registro('cpf' => cpf)).to eq({})
    end

    it 'ninguém sem a flag ou sem a carteira de seguros' do
      account.disable_features!(described_class::FLAG)
      expect(catalogo).not_to include(described_class)

      account.enable_features!(described_class::FLAG)
      sem_a_carteira!(account)
      expect(catalogo).not_to include(described_class)
    end

    # Pediria o CPF à toa: a corretora que ainda não guardou seguro atende como antes.
    it 'na conversa, do primeiro seguro guardado, mesmo sem CPF, até o último sair' do
      guardado = Carteira::Apolice.find_by!(dono_documento: cpf)
      guardado.update!(dono_documento: nil)
      expect(described_class.no_turno?(conversa)).to be(true)

      guardado.update!(inicio_vigencia: nil, fim_vigencia: 2.years.ago.to_date)
      create(:carteira_apolice, account: create(:account), dono_documento: cpf)
      expect(described_class.no_turno?(conversa)).to be(false)

      primeiro = create(:carteira_apolice, account: account, dono_documento: cpf)
      expect(described_class.no_turno?(conversa)).to be(true)

      primeiro.destroy!
      expect(described_class.no_turno?(conversa)).to be(false)
    end

    it 'fora: o interno, a Lia, o Guia e o agente com uma ferramenta própria de mesmo nome' do
      lia = Autonomia::Agents::Agent.create!(account: account, name: 'Lia', agent_type: 'insurance_quote', status: :active, enabled: true,
                                             instruction: 'Atenda.', config: { Autonomia::Agents::OpcaoDoSeguro::CHAVE => true })

      expect(catalogo(ligar_o_seguro_no!(criar_ajudante(account)))).not_to include(described_class)
      expect(lia.ferramentas_nativas.to_a).not_to include(described_class::SLUG)
      guia = ligar_o_seguro_no!(criar_principal(account, nome: 'Guia', config: { 'system_key' => Autonomia::Guide::Seed::SYSTEM_KEY }))
      expect(guia.ferramentas_nativas.to_a).not_to include(described_class::SLUG)
      propria = Autonomia::Agents::Tool.create!(account: account, agent: agent, name: 'Seguros', slug: 'seguros_meus',
                                                endpoint_url: 'https://adapters.example.com/seguros', param_schema: [])
      propria.update_column(:slug, described_class::SLUG) # rubocop:disable Rails/SkipsModelValidations
      expect(agent.reload.ferramentas_nativas.to_a).not_to include(described_class::SLUG)
    end

    it 'dá quatro rodadas ao turno: a consulta vazia, a com os dados do cliente, a das coberturas de um seguro e a da procura no texto' do
      account.disable_features!('memoria_sob_demanda')
      expect(Autonomia::Agents::RodadasDoTurno.para(agent.reload)).to eq(max_rodadas: 4, max_segundos: nil, uma_escrita_por_turno: true)

      account.disable_features!(described_class::FLAG)
      expect(Autonomia::Agents::RodadasDoTurno.para(agent.reload)).to eq(max_rodadas: 1, max_segundos: nil)
    end

    it 'vai à ligação do WhatsApp, e não à dos outros canais, mesmo os em que o texto consulta' do
      ferramenta = Autonomia::Agents::Tools::Bound.new(native: described_class, agent: agent)
      na_ligacao = ->(conversation) { Autonomia::Agents::Voz::Ferramentas::DoModelo.na_ligacao(agent, [ferramenta], conversation) }

      expect(na_ligacao.call(conversa)).to eq([ferramenta])
      expect([*nos_canais_sem_numero, no_telegram].map(&na_ligacao)).to all(be_empty)
      expect(na_ligacao.call(nil)).to be_empty
    end

    # #4204: o Construtor escrevia "encaminhe para a equipe", e o agente obedecia com a resposta na mão.
    it 'com a consulta no turno, responder sobre o seguro vale sobre a instrução do dono, e vem depois dela' do
      agent.update!(instruction: 'Se perguntarem de um caso concreto, encaminhe para a equipe.', handoff_rule: 'Todo sinistro.')
      criar_apolice(create(:contact, account: account), numero: '1')
      entrega = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil, origin_message_id: 1)
      instrucoes = lambda do |**opcoes|
        Autonomia::Agents::Answerer.new(agent: agent.reload, query: 'cobre?', delivery: entrega, **opcoes).send(:montar_prompt, []).instructions
      end
      regra = Autonomia::Agents::OpcaoDoSeguro::REGRA

      texto = instrucoes.call(trust_instruction: true)
      expect(texto.index(regra)).to be > texto.index('Todo sinistro.')
      expect(texto.index('Todo sinistro.')).to be > texto.index('encaminhe para a equipe')
      expect(instrucoes.call(trust_instruction: false)).not_to include(regra)
      expect(instrucoes.call(trust_instruction: true, prova: true)).not_to include(regra)

      ligar_o_seguro_no!(agent, ligado: false)
      expect(instrucoes.call(trust_instruction: true)).not_to include(regra)
    end

    # #4204: o texto do ramo com que o agente nasceu também mandava passar para a equipe.
    it 'com a consulta no turno, as travas do texto do ramo não vão ao modelo; sem a opção, o pedido é o de sempre' do
      freeze_time # o pedido leva a hora: a virada do minuto não é diferença
      opcao = Autonomia::Agents::OpcaoDoSeguro
      textos = Autonomia::Segmentos::Bloco::TEXTOS.select { |segmento, _| segmento.start_with?('seguros/') }.values
      expect(opcao::TRAVAS_DO_RAMO - textos.flat_map { |texto| texto.lines.map(&:strip) }).to be_empty

      textos.each do |texto|
        agent.update!(config: agent.config.merge('base' => { 'segmento' => 'seguros/corretora', 'versao' => 'v', 'texto' => texto }))
        pedido = lambda do |ligado|
          Autonomia::Agents::Answerer.new(agent: ligar_o_seguro_no!(agent, ligado: ligado).reload, query: 'cobre?', trust_instruction: true)
                                     .send(:montar_prompt, []).then { |prompt| [prompt.instructions, prompt.input] }
        end
        account.disable_features!(described_class::FLAG)
        sem_a_opcao_existir = pedido.call(false)
        account.enable_features!(described_class::FLAG)

        expect(pedido.call(false)).to eq(sem_a_opcao_existir)
        expect(sem_a_opcao_existir.to_json).to include(texto.to_json[1..-2])
        com_a_opcao = pedido.call(true).last.to_json
        expect(opcao::TRAVAS_DO_RAMO.select { |trava| com_a_opcao.include?(trava.to_json[1..-2]) }).to be_empty
        expect(com_a_opcao).to include('CONTEXTO DA CONTA')
      end
    end

    it 'no turno: o WhatsApp oficial, o Instagram, o Messenger, o site, o e-mail e o Testar; não o Copiloto nem os outros canais' do
      no_turno = lambda do |confia, conversation = nil|
        entrega = conversation && Autonomia::Agents::Tools::Delivery.new(conversation: conversation, agent_inbox: nil, origin_message_id: 1)
        Autonomia::Agents::Answerer.new(agent: agent.reload, query: 'oi', trust_instruction: confia, delivery: entrega)
                                   .send(:enabled_agent_tools).map(&:slug)
      end

      expect(no_turno.call(true)).to include(described_class::SLUG)
      expect(no_turno.call(true, conversa)).to include(described_class::SLUG)
      expect(no_turno.call(false)).not_to include(described_class::SLUG)
      expect(nos_canais_sem_numero.map { |nela| no_turno.call(true, nela) }).to all(include(described_class::SLUG))
      expect(no_turno.call(true, no_telegram)).not_to include(described_class::SLUG)

      Carteira::Apolice.where(account: account).destroy_all
      expect(no_turno.call(true)).to include(described_class::SLUG)
      expect(no_turno.call(true, conversa)).not_to include(described_class::SLUG)
    end

    # #4204 com #4147: a regra manda responder sem confirmar antes, e quem confere de quem é o seguro é a consulta. Uma conversa nova para
    # cada caso: o CPF que a pessoa escreveu e a placa que ela manda depois se somam.
    it 'nos canais sem número, com a regra no pedido, a consulta sem os dois dados não devolve seguro nenhum' do
      meu_cpf = "Meu CPF é #{cpf}"
      [[meu_cpf, {}], [meu_cpf, { cpf: cpf }], ['Meu seguro cobre vidro?', { placa: 'ABC1D23' }]].each do |disse, dados|
        nos_canais_sem_numero.each do |nela|
          create(:message, account: account, inbox: nela.inbox, conversation: nela, message_type: :incoming, content: disse)
          entrega = Autonomia::Agents::Tools::Delivery.new(conversation: nela, agent_inbox: nil, origin_message_id: 1)
          pedido = Autonomia::Agents::Answerer.new(agent: agent.reload, query: 'cobre?', trust_instruction: true, delivery: entrega)
          expect(pedido.send(:montar_prompt, []).instructions).to include(Autonomia::Agents::OpcaoDoSeguro::REGRA)

          resposta = consultar(nela, **dados)
          expect(resposta['situacao']).to be_in(%w[precisa_confirmar falta_cpf falta_dado cpf_nao_escrito])
          expect(resposta.keys - %w[situacao orientacao assistencia]).to be_empty
          expect(resposta.to_json).not_to include('EX-000111', cpf)
        end
      end
    end
  end

  describe 'a jornada' do
    it 'pede a confirmação, responde na hora quando bate e reconhece o número da próxima vez' do
      expect(consultar['situacao']).to eq('precisa_confirmar')

      resposta = consultar(cpf: '100.200.300-88', placa: 'ABC1D23')
      expect(resposta['situacao']).to eq('seguros')
      expect(resposta['seguros'].pluck('numero_da_apolice')).to eq(['EX-000111'])
      expect(resposta.to_json).not_to include(cpf)

      expect(consultar['situacao']).to eq('seguros')
    end

    it 'traz as coberturas do seguro, pela posição quando há mais de um' do
      outro = create(:carteira_apolice, account: account, dono_documento: cpf, numero: 'EX-000222', numero_chave: 'EX000222')
      guardar_pdf_na(outro)
      outro.update!(coberturas: { 'linhas' => [{ 'nome' => 'Vidros', 'contratada' => true }] }, coberturas_do_pdf: outro.pdf.blob_id)

      resposta = consultar(cpf: cpf, placa: 'ABC1D23', seguro: '2')
      expect(resposta['seguros'].to_h { |seguro| seguro.values_at('numero_da_apolice', 'coberturas') }).to include('EX-000222' => ['Vidros'])
    end

    it 'a placa numa mensagem e o CPF noutra: não pede tudo de novo' do
      sem_cpf = conversa_na(canal.inbox, source_id: '5511900000032')
      expect(consultar(sem_cpf, placa: 'ABC1D23')['situacao']).to eq('falta_cpf')

      expect(consultar(placa: 'ABC1D23')['situacao']).to eq('seguros')
    end

    it 'o número da ficha recebe os seguros sem mandar nada' do
      conversa.contact.update!(phone_number: '+5511900000031')
      Carteira::Apolice.find_by!(dono_documento: cpf).update!(contact: conversa.contact)

      expect(consultar['seguros'].pluck('numero_da_apolice')).to eq(['EX-000111'])
    end

    it 'só com a placa, quem não se sabe quem é recebe o telefone da assistência, e nada mais do seguro' do
      apolice = Carteira::Apolice.find_by!(dono_documento: cpf)
      guardar_pdf_na(apolice)
      apolice.update!(coberturas: { 'linhas' => [{ 'nome' => 'Guincho', 'contratada' => true, 'telefone' => '0800 000 0004' }] },
                      coberturas_do_pdf: apolice.pdf.blob_id)
      resposta = consultar(conversa_na(canal.inbox, source_id: '5511900000032'), placa: 'abc-1d23')

      assistencia = { 'seguradora' => apolice.seguradora, 'telefones' => ['Guincho: 0800 000 0004'] }
      expect(resposta.except('orientacao')).to eq('situacao' => 'falta_cpf', 'assistencia' => assistencia)
    end

    it 'quem já é conhecido e fala de um carro que não é dele aqui recebe o telefone desse carro' do
      create(:carteira_apolice, account: account, seguradora: 'Outra Exemplo', placa: 'DEF4G56')
      consultar(cpf: cpf, placa: 'ABC1D23')

      expect(consultar).not_to have_key('assistencia')
      expect(consultar(placa: 'DEF4G56')).to include('situacao' => 'seguros', 'assistencia' => include('seguradora' => 'Outra Exemplo'))
    end

    it 'a apólice ainda não lida: a consulta marca a volta com a resposta, e o turno da volta não marca outra' do
      allow(Carteira::Coberturas).to receive(:liberada?).and_return(true)
      apolice = Carteira::Apolice.find_by!(numero: 'EX-000111')
      guardar_pdf_na(apolice)
      volta = Autonomia::Agents::Operate::CoberturaLidaJob

      expect { expect(consultar(cpf: cpf, placa: 'ABC1D23')['situacao']).to eq('seguros') }.not_to have_enqueued_job(volta)
      expect { expect(consultar(cobertura: true)['situacao']).to eq('lendo') }
        .to have_enqueued_job(volta).with(conversa.id, include('agente' => agent.id, 'apolice' => apolice.id, 'assunto' => 'cobertura',
                                                               'pedida_em' => kind_of(Integer)))

      passagem = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil, passagem: 7)
      passagem.janela = [41, 42]
      expect { described_class.new(agent: agent, params: { cobertura: true }, delivery: passagem).call }
        .to have_enqueued_job(volta).with(conversa.id, include('mensagem' => 42))

      entrega = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil, evento: 'cobertura_lida', marca_do_evento: 'x')
      expect { described_class.new(agent: agent, params: { cobertura: true }, delivery: entrega).call }.not_to have_enqueued_job(volta)

      evento = Autonomia::Agents::Tools::EventoDaCobertura.do_pedido(apolice.reload)
      apolice.update!(coberturas: { 'linhas' => [{ 'nome' => 'Vidros', 'contratada' => true }] })
      fala = lambda do
        create(:message, account: account, conversation: conversa, message_type: :outgoing, sender: create(:agent_bot, account: account),
                         content_attributes: { 'autonomia_reply_to_message_id' => 1 })
      end
      consultar
      fala.call
      expect(evento.motivo_para_calar(conversa)).to be_nil

      conversa.messages.outgoing.destroy_all
      consultar(cobertura: true)
      expect(evento.motivo_para_calar(conversa)).to be_nil
      fala.call
      expect(evento.motivo_para_calar(conversa)).to eq('ja_respondida')

      { 'x' => false, evento.marca => true }.each do |marca, em_maos|
        entrega = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil, evento: 'cobertura_lida', marca_do_evento: marca)
        described_class.new(agent: agent, params: { cobertura: true }, delivery: entrega).call
        expect(entrega.cobertura_em_maos?).to be(em_maos)
      end
    end

    # #4146
    describe 'a parcela e o PDF' do
      let(:apolice) { Carteira::Apolice.find_by!(numero: 'EX-000111') }
      let(:volta) { Autonomia::Agents::Operate::CoberturaLidaJob }

      def com_pdf(uma, guardado = { 'linhas' => [{ 'nome' => 'Vidros', 'contratada' => true }], 'pagamento' => { 'quantidade' => 10 },
                                    'so_dele' => true })
        guardar_pdf_na(uma)
        uma.update!(coberturas: guardado, coberturas_do_pdf: uma.pdf.blob_id)
      end

      # -> [os cartões que o turno marcou, a resposta da consulta].
      def turno(entrega: nova_entrega, **params)
        resposta = JSON.parse(described_class.new(agent: agent, params: params.stringify_keys, delivery: entrega).call)
        [entrega.cartoes, resposta]
      end

      def nova_entrega(mensagem = 1)
        Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil, origin_message_id: mensagem)
      end

      def do_cliente(texto, quando)
        create(:message, account: account, conversation: conversa, message_type: :incoming, content: texto, created_at: quando).id
      end

      def saiu_o_pdf(quando)
        create(:message, account: account, conversation: conversa, message_type: :outgoing, sender: create(:agent_bot, account: account),
                         created_at: quando, content_attributes: { described_class::EntregaDaApolice::CHAVE_DO_BLOB => apolice.pdf.blob_id })
      end

      it 'responde as parcelas, e diz ao agente que não vê se foi paga' do
        com_pdf(apolice)
        resposta = consultar(cpf: cpf, placa: 'ABC1D23', parcela: true)

        expect(resposta['seguros'].sole['pagamento']).to eq('quantas' => 10)
        expect(resposta['orientacao']).to include('não vê se ela já foi paga', 'não está escrito, diga quantas são', 'a data não aparece na apólice')
      end

      it 'marca o PDF do seguro dele uma vez no turno, e só depois de saber quem ele é' do
        com_pdf(apolice)
        expect(turno(pdf: 'mandar')).to match([[], hash_excluding('pdf')])

        entrega = nova_entrega
        cartoes, resposta = turno(entrega: entrega, cpf: cpf, placa: 'ABC1D23', pdf: 'mandar')
        expect(cartoes.sole).to include('tipo' => 'apolice_do_cliente', 'chave' => "#{apolice.id}:#{apolice.pdf.blob_id}",
                                        'posicao' => 'antes')
        expect(resposta['pdf']).to include('vai agora')

        %w[mandar mandar_de_novo].each { |pedido| expect(turno(entrega: entrega, pdf: pedido).first.size).to eq(1) }
        expect(turno.first).to be_empty
      end

      it 'o que acabou de sair não vai de novo, a não ser que ele diga que não chegou' do
        com_pdf(apolice)
        consultar(cpf: cpf, placa: 'ABC1D23')
        saiu_o_pdf(1.minute.ago)
        depois = do_cliente('não chegou', Time.current)

        expect(turno(pdf: 'mandar')).to match([[], include('pdf' => described_class::PDF_JA_FOI)])
        expect(turno(entrega: nova_entrega(depois), pdf: 'mandar_de_novo').first.sole['chave']).to end_with(":de_novo:#{depois}")
      end

      it 'o "manda em pdf" escrito antes de ele ver o arquivo não vira reenvio; o que o turno leu depois, sim' do
        com_pdf(apolice)
        consultar(cpf: cpf, placa: 'ABC1D23')
        antes = do_cliente('manda em pdf', 40.seconds.ago)
        saiu_o_pdf(30.seconds.ago)
        saindo = do_cliente('em pdf, por favor', 27.seconds.ago)

        [antes, saindo].each do |mensagem|
          expect(turno(entrega: nova_entrega(mensagem), pdf: 'mandar_de_novo')).to match([[], include('pdf' => described_class::PDF_ACABOU_DE_IR)])
        end

        entrega = nova_entrega(antes).tap { |uma| uma.ler_no_turno([do_cliente('não chegou', Time.current)]) }
        expect(turno(entrega: entrega, pdf: 'mandar_de_novo').first.size).to eq(1)
      end

      it 'no turno sem mensagem de origem, vale a última que ele leu, e não a que chegou depois' do
        com_pdf(apolice)
        consultar(cpf: cpf, placa: 'ABC1D23')
        antes = do_cliente('manda em pdf', 40.seconds.ago)
        saiu_o_pdf(30.seconds.ago)
        depois = do_cliente('ok', Time.current)
        com_a_janela = ->(*ids) { nova_entrega(nil).tap { |uma| uma.janela = ids } }

        expect(turno(entrega: com_a_janela.call(antes), pdf: 'mandar_de_novo').first).to be_empty
        expect(turno(entrega: com_a_janela.call(antes, depois), pdf: 'mandar_de_novo').first.size).to eq(1)
      end

      it 'com dois seguros, pergunta de qual é e não manda nenhum' do
        com_pdf(apolice)
        com_pdf(create(:carteira_apolice, account: account, dono_documento: cpf, numero: 'EX-000222', numero_chave: 'EX000222'))
        consultar(cpf: cpf, placa: 'ABC1D23')

        expect(turno(pdf: 'mandar')).to match([[], include('pdf' => Carteira::SegurosParaOAgente::PDF_DE_QUAL)])
        expect(turno(pdf: 'mandar', seguro: '2').first.size).to eq(1)
      end

      it 'ainda não lida: cada coisa que ele pediu tem a sua volta, e a resposta dada neste turno a dispensa' do
        allow(Carteira::Coberturas).to receive(:liberada?).and_return(true)
        guardar_pdf_na(apolice)
        consultar(cpf: cpf, placa: 'ABC1D23')

        expect { expect(consultar(parcela: true, pdf: 'mandar')['situacao']).to eq('lendo') }
          .to have_enqueued_job(volta).with(conversa.id, include('assunto' => 'parcela'))
          .and have_enqueued_job(volta).with(conversa.id, include('assunto' => 'pdf'))

        apolice.reload.update!(coberturas: { 'linhas' => [{ 'nome' => 'Vidros', 'contratada' => true }], 'pagamento' => { 'quantidade' => 10 },
                                             'so_dele' => true })
        consultar(parcela: true, pdf: 'mandar')
        create(:message, account: account, conversation: conversa, message_type: :outgoing, sender: create(:agent_bot, account: account),
                         content_attributes: { 'autonomia_reply_to_message_id' => 1 })
        calou = Carteira::Coberturas::ASSUNTOS.index_with do |assunto|
          Autonomia::Agents::Tools::EventoDaCobertura.do_pedido(apolice.reload, assunto).motivo_para_calar(conversa)
        end
        expect(calou).to eq('cobertura' => nil, 'parcela' => 'ja_respondida', 'pdf' => 'ja_respondida', 'texto' => nil)
      end

      it 'no Testar, mostra as parcelas do exemplo e diz que ali o arquivo não sai' do
        resposta = JSON.parse(described_class.new(agent: agent, params: { 'pdf' => 'mandar' }).call)

        expect(resposta['pdf']).to eq(described_class::PDF_NO_TESTE)
        expect(resposta['seguros'].sole['pagamento']).to include('quantas' => 10, 'forma' => 'Cartão de crédito', 'proxima' => include('R$ 240,00'))
      end
    end

    it 'deixa no log a conversa e o resultado, sem nada do cliente' do
      linhas = []
      allow(Rails.logger).to receive(:info) { |linha| linhas << linha.to_s }
      consultar(cpf: cpf, placa: 'ABC1D23')

      linha = linhas.find { |uma| uma.include?('consulta_de_seguro') }
      expect(linha).to include("conv=#{conversa.id}", 'situacao=seguros', 'reconhecido=cpf', 'assistencia=false')
      expect(linha).not_to include(cpf)
      expect(linha).not_to include('ABC1D23')
    end

    # O teste de 22/12/2026: o cliente errou a placa, confirmou com o nascimento, e o modelo comparou a placa errada com a da
    # apólice e não respondeu.
    it 'errou a placa e confirmou com o nascimento: vêm os seguros, sem a placa de verdade' do
      Carteira::Apolice.find_by!(dono_documento: cpf).update!(bem: 'Carro Exemplo 1.0 2024 Placa: ABC1D23', segurado_nascimento: '1985-03-10')

      expect(consultar(cpf: cpf, placa: 'AAA1B23')['situacao']).to eq('nao_bateu')
      resposta = consultar(cpf: cpf, nascimento: '1985-03-10')
      expect(resposta['situacao']).to eq('seguros')
      expect(resposta['seguros'].pluck('o_que_esta_segurado')).to eq(['Carro Exemplo 1.0 2024'])
      expect(resposta.to_json).not_to include('ABC1D23')
    end

    it 'com dois carros iguais, a placa certa diz de qual seguro ele fala' do
      Carteira::Apolice.find_by!(dono_documento: cpf).update!(bem: 'Carro Exemplo 2022')
      create(:carteira_apolice, account: account, dono_documento: cpf, numero: 'EX-000222', numero_chave: 'EX000222', placa: 'DEF4G56',
                                bem: 'Carro Exemplo 2022')

      seguros = consultar(cpf: cpf, placa: 'DEF4G56')['seguros']
      expect(seguros.to_h { |seguro| seguro.values_at('numero_da_apolice', 'placa') })
        .to eq('EX-000111' => nil, 'EX-000222' => Carteira::SegurosParaOAgente::E_A_DELE)
    end

    it 'cada caminho que não dá certo diz o que fazer, sem contar se existe seguro' do
      expect(consultar(cpf: '10020030000')['situacao']).to eq('cpf_invalido')
      expect(consultar(cpf: cpf)['situacao']).to eq('falta_dado')
      errado = consultar(cpf: cpf, placa: 'XYZ9A87')
      expect(errado['situacao']).to eq('nao_bateu')
      expect(consultar(cpf: '40050060007', placa: 'XYZ9A87')).to eq(errado)
      3.times { consultar(cpf: cpf, placa: 'XYZ9A87') }
      expect(consultar(cpf: cpf, placa: 'ABC1D23')['situacao']).to eq('muitas_tentativas')
      expect(consultar['situacao']).to eq('muitas_tentativas')
      expect(consultar(cpf: '11.222.333/0001-81')['situacao']).to eq('empresa')
    end

    it 'o cliente confirmado sem seguro atual vai para a equipe' do
      consultar(cpf: cpf, placa: 'ABC1D23')
      Carteira::Apolice.where(account_id: account.id).find_each { |apolice| apolice.update!(fim_vigencia: 2.years.ago.to_date) }

      expect(consultar['situacao']).to eq('sem_seguro')
    end

    # #4066
    it 'a ficha que só tem um seguro que chegou pelo e-mail vai para a equipe, com ou sem a placa e o CPF, e o CPF de outra ficha ainda vale' do
      conversa.contact.update!(phone_number: '+5511900000031')
      apolice = create(:carteira_apolice, account: account, contact: conversa.contact, dono_documento: nil)
      apolice.eventos.create!(tipo: 'chegou_planilha', quando: Time.current, valores: { Carteira::SoPeloEmail::CHAVE => true })
      do_cpf = { cpf: '40050060007', placa: 'XYZ9A87' }

      expect(consultar['situacao']).to eq('a_conferir')
      expect(consultar(**do_cpf)['situacao']).to eq('a_conferir')
      expect(consultar(placa: 'XYZ9A87')['situacao']).to eq('a_conferir')
      expect(consultar(cpf: cpf, placa: 'ABC1D23')['situacao']).to eq('seguros')
    end

    it 'com um seguro vencido à mostra e outro que vale a conferir, avisa sem mostrar o outro' do
      conversa.contact.update!(phone_number: '+5511900000031')
      vencido, atual = [1.month.ago, 11.months.from_now].map.with_index do |fim, posicao|
        create(:carteira_apolice, account: account, contact: conversa.contact, dono_documento: nil, numero: "EX-90#{posicao}",
                                  numero_chave: "EX90#{posicao}", inicio_vigencia: (fim - 1.year).to_date, fim_vigencia: fim.to_date)
      end
      expect(consultar).not_to have_key('atencao')

      atual.eventos.create!(tipo: 'chegou_planilha', quando: Time.current, valores: { Carteira::SoPeloEmail::CHAVE => true })
      resposta = consultar
      expect(resposta).to include('situacao' => 'seguros', 'atencao' => Carteira::FichaDoNumero::OUTRO_A_CONFERIR)
      expect(resposta.to_json).to include(vencido.numero)
      expect(resposta.to_json).not_to include(atual.numero)
    end

    it 'toda orientação em que o cliente fica sem os seguros começa pela emergência' do
      expect(described_class::ORIENTACOES.except(:outro_canal, :lendo, :seguros).values).to all(start_with(described_class::EMERGENCIA))
    end

    # #4184
    it 'na emergência, o telefone vem na mesma resposta e antes de qualquer procura' do
      resposta = consultar(cpf: cpf, placa: 'ABC1D23')

      expect(resposta['orientacao']).to include('passe nesta resposta o telefone da assistência', 'sem procurar mais nada antes')
      expect(resposta['orientacao'].index('Batida, roubo ou guincho')).to be < resposta['orientacao'].index('`procurar`')
    end

    it 'enquanto procura no texto, o cliente vê "digitando"; na consulta de sempre, e na ligação, não' do
      digitando = instance_double(Conversations::ChannelTyping::Deliverer, perform: nil)
      allow(Conversations::ChannelTyping::Deliverer).to receive(:new).and_return(digitando)
      consultar(cpf: cpf, placa: 'ABC1D23')
      expect(digitando).not_to have_received(:perform)

      consultar(procurar: 'cobre retrovisor?')
      expect(digitando).to have_received(:perform).once
      expect(Conversations::ChannelTyping::Deliverer).to have_received(:new).with(conversation: conversa, typing_status: 'on', timeout: 3)

      na_ligacao = Autonomia::Agents::Tools::Delivery.new(conversation: conversa, agent_inbox: nil, origin_message_id: 1).tap(&:na_ligacao!)
      described_class.new(agent: agent, params: { 'procurar' => 'cobre retrovisor?' }, delivery: na_ligacao).call
      expect(digitando).to have_received(:perform).once
    end

    it 'no Testar, a pergunta que iria ao texto diz que ali não há PDF' do
      resposta = JSON.parse(described_class.new(agent: agent, params: { 'procurar' => 'enchente?' }).call)

      expect(resposta['procura']).to eq(described_class::PROCURA_NO_TESTE)
    end

    it 'no Testar, responde com um seguro de exemplo, sem ler nada da corretora' do
      resposta = JSON.parse(described_class.new(agent: agent, params: { 'cpf' => cpf }).call)

      expect(resposta['situacao']).to eq('seguros')
      expect(resposta['orientacao']).to start_with(Carteira::SeguroDeExemplo::TESTE)
      expect(resposta['seguros'].sole).to include('numero_da_apolice' => 'EXEMPLO-001', 'situacao' => 'valendo hoje',
                                                  'coberturas' => include(start_with('Vidros')))
      expect(resposta['hoje']).to be_between(*resposta['seguros'].sole.values_at('comeca', 'termina'))
      expect(resposta.to_json).not_to include('EX-000111')
    end

    it 'no canal ligado por outro sistema não consulta nada' do
      de_fora = conversa_na(create(:channel_api, account: account).inbox)
      expect(consultar(de_fora, cpf: cpf, placa: 'ABC1D23')['situacao']).to eq('outro_canal')
      expect(Carteira::Confirmacao.count).to eq(0)
    end
  end
end
