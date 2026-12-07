require 'rails_helper'

RSpec.describe Autonomia::Automacao::Valores do
  let(:account) { create(:account) }
  let(:contato) { create(:contact, account: account, name: 'Maria', custom_attributes: { 'apolice.numero' => '991' }) }
  let(:conversa) { create(:conversation, account: account, contact: contato, custom_attributes: { 'origem' => 'anuncio' }) }
  let(:valores) { described_class.new(alvo: conversa, quem: nil) }

  it 'lê campos da conversa e do contato' do
    expect(valores.ler('conversa.id')).to eq(conversa.display_id)
    expect(valores.ler('mensagem.tipo')).to be_nil
    expect(valores.ler('conversa.caixa_id')).to eq(conversa.inbox_id)
    expect(valores.ler('contato.nome')).to eq('Maria')
  end

  it 'lê a mensagem do gatilho: recebida, enviada ou nota', :aggregate_failures do
    tipo = lambda do |message_type, privada = false|
      mensagem = build(:message, conversation: conversa, account: account, message_type: message_type, private: privada)
      described_class.new(alvo: conversa, mensagem: mensagem, quem: nil).ler('mensagem.tipo')
    end

    expect([tipo.call(:incoming), tipo.call(:outgoing), tipo.call(:outgoing, true)]).to eq(%w[recebida enviada nota])
  end

  # #2496: o salvar recusa o que não está em FECHADOS; se a lista e o que a mensagem devolve divergirem, a condição
  # certa seria recusada, ou a errada passaria e nunca casaria.
  it 'tem como opções da mensagem exatamente o que a mensagem pode valer', :aggregate_failures do
    lido = lambda do |caminho, message_type, privada|
      mensagem = build(:message, conversation: conversa, account: account, message_type: message_type, private: privada)
      described_class.new(alvo: conversa, mensagem: mensagem, quem: nil).ler(caminho)
    end
    formas = [[:incoming, false], [:outgoing, false], [:outgoing, true], [:template, false]]

    # `mensagem.primeira` e `conversa.iniciada_por` dependem das mensagens gravadas: primeira_mensagem_spec. A resposta
    # durante a espera (G11): resposta_spec. `card.tem_reuniao_marcada` (G32): g32_reuniao_spec.
    # `contato.tem_reuniao_marcada` (#2710): reuniao_lembrete_e_contato_spec. A situação do envio (#2680): envio_spec.
    # O nome da campanha (#2681) é escrito, sem opções fechadas: resposta_da_campanha_spec.
    # Quem cuidava antes está ausente (G9): gatilho_troca_de_responsavel_spec. `card.origem` (G29): origem_do_card_spec.
    # A nova entrada na etapa (G50): g50_se_repetir_spec.
    de_fora = %w[conversa.iniciada_por card.tem_reuniao_marcada contato.tem_reuniao_marcada envio.situacao card.origem
                 gatilho.responsavel_anterior_ausente card.entrou_de_novo]
    expect(described_class::FECHADOS.keys)
      .to match_array(described_class::MENSAGEM.keys - ['mensagem.campanha'] + described_class::RESPOSTA.keys + de_fora +
                      Autonomia::Automacao::Ausencia::FECHADOS.keys + Autonomia::Automacao::HorarioDeAtendimento::FECHADOS.keys)
    described_class::FECHADOS.slice('mensagem.tipo', 'mensagem.privada').each do |caminho, fechado|
      expect(formas.map { |forma| lido.call(caminho, *forma) }.uniq).to match_array(fechado['opcoes'])
    end
  end

  it 'lê atributo personalizado pela chave, mesmo com ponto' do
    expect(valores.ler('conversa.atributos.origem')).to eq('anuncio')
    expect(valores.ler('contato.atributos.apolice.numero')).to eq('991')
    expect(valores.ler('contato.atributos.ausente')).to be_nil
  end

  it 'só aceita caminho da lista' do
    expect(described_class.caminho_valido?('contato.atributos.placa')).to be(true)
    expect(described_class.caminho_valido?('contato.atributos.')).to be(false)
    expect(described_class.caminho_valido?('contato.senha')).to be(false)
    expect { valores.ler('contato.senha') }.to raise_error(ArgumentError)
  end

  describe 'alvo card e contato (#2499)' do
    # O valor da venda pede quem vê valores de venda (#2597): o administrador vê.
    let(:funil_admin) { create(:user, account: account, role: :administrator) }
    let(:funil) { create_crm_pipeline(account: account, user: funil_admin) }
    let(:card) do
      novo_card(primary_conversation: conversa, title: 'Seguro auto', value_cents: 180_050, custom_attributes: { 'vencimento' => '2026-12-01' })
    end

    def novo_card(**atributos)
      Crm::Card.create!(account: account, pipeline: funil.first, stage: funil.last, title: 'Pedido', currency: 'BRL', contact: contato, **atributos)
    end

    it 'lê o card e, pelas pontes, a conversa principal e o contato', :aggregate_failures do
      valores = described_class.new(alvo: card, quem: funil_admin)

      expect(valores.ler('card.titulo')).to eq('Seguro auto')
      expect(valores.ler('card.valor')).to eq(BigDecimal('1800.50'))
      expect(valores.ler('card.etapa_id')).to eq(card.stage_id)
      expect(valores.ler('card.atributos.vencimento')).to eq('2026-12-01')
      expect(valores.ler('conversa.id')).to eq(conversa.display_id)
      expect(valores.ler('contato.nome')).to eq('Maria')
    end

    # Decisão do #2499 (PR2a): o card sem valor lê zero, não vazio, como no quadro (value_cents é obrigatório, padrão 0).
    # "Valor maior que 0" separa o card com valor; "está vazio" nunca casa no card.
    it 'o card sem valor lê zero' do
      expect(described_class.new(alvo: novo_card, quem: funil_admin).ler('card.valor')).to eq(0)
    end

    # G29 (#2702): de onde o card veio e o anúncio do formulário. O grupo de cada source: origem_do_card_spec.
    it 'lê a origem do card e o nome do anúncio do formulário', :aggregate_failures do
      lead = novo_card(source: Crm::MetaAds::LeadForms::Importer::SOURCE,
                       metadata: { 'meta_lead_form' => { 'ad_name' => 'Apartamento Jardim', 'form_name' => 'Visita' } })
      da_conversa = novo_card(source: 'Channel::Whatsapp')

      expect(described_class.new(alvo: lead, quem: nil).ler('card.origem')).to eq('formulario_de_anuncio')
      expect(described_class.new(alvo: lead, quem: funil_admin).ler('card.anuncio')).to eq('Apartamento Jardim')
      expect(described_class.new(alvo: lead, quem: nil).ler('card.anuncio')).to be_nil # #3474: sem pessoa, o anúncio fica fechado
      expect(described_class.new(alvo: da_conversa, quem: nil).ler('card.origem')).to eq('conversa')
      expect(described_class.new(alvo: da_conversa, quem: funil_admin).ler('card.anuncio')).to be_nil
    end

    it 'lê vazio quando a ponte falta: card sem conversa, contato sem card' do
      sem_conversa = novo_card(primary_conversation: nil)

      expect(described_class.new(alvo: sem_conversa, quem: nil).ler('conversa.status')).to be_nil
      expect(described_class.new(alvo: contato, quem: nil).ler('card.titulo')).to be_nil
      expect(described_class.new(alvo: contato, quem: nil).ler('contato.atributos.apolice.numero')).to eq('991')
    end

    it 'diz o que cada alvo alcança' do
      expect(described_class.no_alvo?('card.valor', 'Conversation')).to be(true) # #2716: o card da conversa, só para ler
      expect(described_class.no_alvo?('card.valor', 'Contact')).to be(false)
      expect(described_class.no_alvo?('contato.nome', 'Crm::Card')).to be(true)
      expect(described_class.no_alvo?('conversa.status', 'Contact')).to be(false)
      expect(described_class.no_alvo?('mensagem.tipo', 'Conversation')).to be(true)
    end
  end

  # G23 (#2737): o "ausente até" de quem cuida, na conta da execução. Passou a data, volta a ser presente.
  describe 'responsável ausente' do
    let(:agente) { create(:user, account: account, role: :agent) }

    def ausente!(ate) = agente.account_users.find_by(account: account).update!(ausente_ate: ate)

    it 'na conversa: verdadeiro enquanto o ausente até não passou', :aggregate_failures do
      expect(valores.ler('conversa.responsavel_ausente')).to be(false)

      conversa.update!(assignee: agente)
      ausente!(3.days.from_now)
      expect(described_class.new(alvo: conversa.reload, quem: nil).ler('conversa.responsavel_ausente')).to be(true)

      ausente!(1.minute.ago)
      expect(described_class.new(alvo: conversa.reload, quem: nil).ler('conversa.responsavel_ausente')).to be(false)
    end

    it 'só lê a ausência na conta da execução' do
      outra = create(:account)
      create(:account_user, account: outra, user: agente, ausente_ate: 3.days.from_now)
      conversa.update!(assignee: agente)

      expect(described_class.new(alvo: conversa.reload, quem: nil).ler('conversa.responsavel_ausente')).to be(false)
    end
  end

  # #2503: dentro do horário de atendimento da caixa, agora, no fuso da conta (horário único da caixa, #1619), nunca
  # num fuso fixo nem no da coluna da caixa. A caixa nova abre de segunda a sexta, das 9h às 17h.
  describe 'conversa.no_horario' do
    let(:account) { create(:account, reporting_timezone: 'America/Sao_Paulo') }
    let(:inbox) { create(:inbox, account: account, working_hours_enabled: true) }
    let(:conversa) { create(:conversation, account: account, inbox: inbox, contact: contato) }
    let(:fuso_da_conta) { Time.find_zone('America/Sao_Paulo') }

    def no_horario = described_class.new(alvo: conversa.reload, quem: nil).ler('conversa.no_horario')

    before do
      account.enable_features!(Autonomia::HorarioUnicoCaixa::FEATURE)
      inbox.update_column(:timezone, 'Asia/Tokyo') # rubocop:disable Rails/SkipsModelValidations
    end

    it 'segunda às 10h no fuso da conta está no horário, mesmo sendo 22h no fuso gravado na caixa' do
      travel_to(fuso_da_conta.local(2026, 11, 9, 10)) { expect(no_horario).to be(true) }
    end

    it 'segunda às 21h30 no fuso da conta está fora, mesmo sendo terça 9h30 no fuso gravado na caixa' do
      travel_to(fuso_da_conta.local(2026, 11, 9, 21, 30)) { expect(no_horario).to be(false) }
    end

    it 'no domingo está fora; com outro fuso na conta, a mesma hora muda de lado', :aggregate_failures do
      travel_to(fuso_da_conta.local(2026, 11, 8, 10)) { expect(no_horario).to be(false) }

      account.update!(reporting_timezone: 'Asia/Tokyo')
      travel_to(fuso_da_conta.local(2026, 11, 9, 21, 30)) { expect(no_horario).to be(true) }
    end

    it 'a caixa sem horário de atendimento ligado está sempre no horário' do
      inbox.update!(working_hours_enabled: false)

      travel_to(fuso_da_conta.local(2026, 11, 8, 3)) { expect(no_horario).to be(true) }
    end

    # Revisão: a mesma regra da agente de IA (HorarioDaCaixa, #1691). Sem a flag, o calendário de caixa do CRM manda: segunda
    # 8h30 aberta (no horário da caixa, 20h30 em Tóquio, estaria fechada) e 21h30 fechada (lá, terça 9h30, estaria aberta).
    describe 'sem a flag horario_unico_caixa, com o calendário de caixa do CRM' do
      before do
        account.disable_features!(Autonomia::HorarioUnicoCaixa::FEATURE)
        create(:crm_service_schedule, account: account, owner: inbox, weekdays: [1], hours: [['08:00', '12:00']])
      end

      it 'segue o calendário, e não o horário da caixa', :aggregate_failures do
        travel_to(fuso_da_conta.local(2026, 11, 9, 8, 30)) { expect(no_horario).to be(true) }
        travel_to(fuso_da_conta.local(2026, 11, 9, 21, 30)) { expect(no_horario).to be(false) }
      end

      it 'responde o mesmo que a agente de IA' do
        travel_to(fuso_da_conta.local(2026, 11, 9, 21, 30)) do
          expect(no_horario).to eq(Autonomia::Agents::Operate::HorarioDaCaixa.new(conversation: conversa.reload).aberta_agora)
        end
      end
    end

    it 'é valor fechado, sim ou não' do
      expect(described_class.fechado('conversa.no_horario')).to eq('opcoes' => [true, false], 'operadores' => %w[igual diferente])
    end
  end

  # G53: a mensagem que disparou o "mensagem que falhou" é lida pela marca da execução, sempre presa à conta e à
  # conversa do alvo, e só a que saiu para o cliente.
  describe 'falhou.texto (G53)' do
    let(:recusada) { create(:message, account: account, conversation: conversa, message_type: :outgoing, content: 'Seu boleto vence sexta') }

    def execucao_de(mensagem_id, alvo: conversa, gatilho: 'mensagem.falhou')
      versao = create(:autonomia_automacao_versao, automacao: create(:autonomia_automacao, account: alvo.account))
      create(:autonomia_automacao_execucao, versao: versao, alvo: alvo, chave_gatilho: gatilho, evento: "mensagem.falhou:#{mensagem_id}")
    end

    def lido(execucao, alvo: conversa)
      described_class.new(alvo: Autonomia::Automacao::Contexto.de(alvo, execucao: execucao), quem: nil).ler('falhou.texto')
    end

    it 'lê o texto da mensagem que falhou na conversa da execução' do
      expect(lido(execucao_de(recusada.id))).to eq('Seu boleto vence sexta')
    end

    it 'lê vazio: mensagem de outra conversa, de outra conta, recebida, nota privada ou apagada', :aggregate_failures do
      outra_conversa = create(:conversation, account: account, contact: contato)
      de_outra_conversa = create(:message, account: account, conversation: outra_conversa, message_type: :outgoing, content: 'outra')
      de_outra_conta = create(:message, message_type: :outgoing, content: 'outra conta')
      recebida = create(:message, account: account, conversation: conversa, message_type: :incoming, content: 'recebida')
      nota = create(:message, account: account, conversation: conversa, message_type: :outgoing, private: true, content: 'nota')
      apagada = create(:message, account: account, conversation: conversa, message_type: :outgoing, content: 'apagada',
                                 content_attributes: { deleted: true })

      [de_outra_conversa, de_outra_conta, recebida, nota, apagada].each do |mensagem|
        expect(lido(execucao_de(mensagem.id))).to be_nil, "leu a mensagem #{mensagem.content}"
      end
    end

    it 'lê vazio sem execução, em outro gatilho ou com a marca de outro evento', :aggregate_failures do
      expect(described_class.new(alvo: conversa, quem: nil).ler('falhou.texto')).to be_nil
      expect(lido(execucao_de(recusada.id, gatilho: 'mensagem.criada'))).to be_nil
      expect(lido(execucao_de(recusada.id).tap { |execucao| execucao.update!(evento: "card.parado:#{recusada.id}") })).to be_nil
    end

    it 'só vale no gatilho dela, e só no alvo conversa', :aggregate_failures do
      lugar = Autonomia::Automacao::LugarDoValor
      expect(lugar.fora('falhou.texto', gatilho: { 'tipo' => 'mensagem.falhou' })).to be_nil
      expect(lugar.fora('falhou.texto', gatilho: { 'tipo' => 'mensagem.criada' })).to eq(:falhou_so_no_gatilho)
      expect(lugar.fora('falhou.texto', gatilho: { 'tipo' => 'mensagem.falhou' }, no_filtro: true)).to eq(:falhou_no_filtro)
      expect(lugar.fora('falhou.texto', gatilho: { 'tipo' => 'mensagem.criada' }, no_filtro: true)).to eq(:falhou_so_no_gatilho)
      expect(described_class.no_alvo?('falhou.texto', 'Conversation')).to be(true)
      expect(described_class.no_alvo?('falhou.texto', 'Crm::Card')).to be(false)
    end
  end
end
