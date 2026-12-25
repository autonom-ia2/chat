require 'rails_helper'

# #4082 — a leitura em lote aceita qualquer grupo que a pessoa separa na tela: sem resposta, de um vendedor, de um anúncio.
RSpec.describe Autonomia::Guide::Revisoes::Grupo do
  let(:conta_e_admin) { create_account_and_user }
  let(:account) { conta_e_admin.first }
  let(:admin) { conta_e_admin.last }
  let(:caixa) { create(:inbox, account: account) }

  def conversa(**atributos) = create(:conversation, account: account, inbox: caixa, **atributos)

  def ids(pedido, quem: admin, **params)
    Autonomia::Guide::Revisoes::Selecao.new(account: account, user: quem, params: params.merge(grupo: pedido.to_json)).ids
  end

  def lista(**parametros) = { recurso: 'conversations', parametros: parametros }

  describe 'a lista de conversas' do
    it 'usa os filtros da tela, sem pedir período, e passa de uma página', :aggregate_failures do
      with_modified_env(CONVERSATION_RESULTS_PER_PAGE: '1') do
        minhas = Array.new(2) { conversa(assignee: admin) }
        conversa

        expect(ids(lista(assignee_type: 'me', status: 'all'))).to match_array(minhas.map(&:id))
        expect(ids(lista(status: 'all')).size).to eq(3)
      end
    end

    it 'a que ainda não teve resposta' do
      parada = conversa(first_reply_created_at: nil)
      conversa(first_reply_created_at: 1.hour.ago, waiting_since: nil).update!(waiting_since: nil)

      expect(ids(lista(conversation_type: 'unattended', status: 'all'))).to eq([parada.id])
    end

    it 'procura pelo que foi escrito' do
      achada = conversa
      create(:message, conversation: achada, account: account, inbox: caixa, content: 'Ficou caro demais')
      conversa

      expect(ids(lista(q: 'caro'))).to eq([achada.id])
    end

    it 'com período, vale o dia em que a conversa começou' do
      nova = conversa(created_at: Time.zone.parse('2026-12-10 10:00'))
      conversa(created_at: Time.zone.parse('2026-11-10 10:00'))

      expect(ids(lista(status: 'all'), de: '2026-12-01', ate: '2026-12-31')).to eq([nova.id])
    end

    it 'só com o que a pessoa vê' do
      conversa

      expect(ids(lista(status: 'all'), quem: create(:user, account: account, role: :agent))).to eq([])
    end

    it 'diz o filtro que a tela não tem, em vez de trazer tudo' do
      conversa

      expect { ids(lista(vendedor: '7')) }.to raise_error(Autonomia::Guide::Revisoes::Selecao::Recusado, /vendedor/)
    end

    it 'diz os valores que existem quando o valor não é da tela', :aggregate_failures do
      [[{ conversation_type: 'sem resposta' }, /unattended/], [{ assignee_type: 'eu' }, /unassigned/], [{ inbox_id: 'WhatsApp' }, /número/]]
        .each { |filtro, dito| expect { ids(lista(**filtro)) }.to raise_error(Autonomia::Guide::Revisoes::Selecao::Recusado, dito) }
    end

    it 'o número e o sim valem como na tela' do
      conversa

      expect([ids(lista(status: 'all', da_ia: 1)), ids(lista(status: 'all', da_ia: true))]).to eq([[], []])
    end
  end

  it 'o filtro avançado da tela', :aggregate_failures do
    resolvida = conversa(status: :resolved)
    conversa
    condicao = { attribute_key: 'status', filter_operator: 'equal_to', values: ['resolved'], query_operator: nil }

    expect(ids({ recurso: 'conversations/filter', parametros: { payload: [condicao] } })).to eq([resolvida.id])
    expect { ids({ recurso: 'conversations/filter', parametros: { payload: [condicao], inbox_id: 7 } }) }
      .to raise_error(Autonomia::Guide::Revisoes::Selecao::Recusado, /inbox_id entra nele/)
  end

  describe 'os cards do CRM' do
    around { |exemplo| with_modified_env(CRM_KANBAN_ENABLED: 'true') { exemplo.run } }

    let(:funil) { create_crm_pipeline(account: account, user: admin).first }

    def card(da_conversa, status: 'lost', dono: admin)
      account.crm_cards.create!(title: 'Venda', pipeline: funil, stage: funil.stages.first, contact: da_conversa.contact, owner: dono,
                                primary_conversation: da_conversa, inbox: caixa).update!(status: status)
    end

    def cards(**parametros) = { recurso: 'crm/cards', parametros: parametros }

    it 'as conversas das vendas de um vendedor', :aggregate_failures do
      dele, de_outro, aberta = Array.new(3) { conversa }
      card(dele)
      card(de_outro, dono: create(:user, account: account, role: :administrator))
      card(aberta, status: 'open')

      expect(ids(cards(owner_id: admin.id.to_s, result: 'lost'))).to eq([dele.id])
      expect(ids(cards(owner_id: admin.id.to_s))).to contain_exactly(dele.id, aberta.id)
    end

    it 'diz os valores que existem quando o valor não é do CRM', :aggregate_failures do
      expect { ids(cards(result: 'perdida')) }.to raise_error(Autonomia::Guide::Revisoes::Selecao::Recusado, /lost/)
      expect { ids(cards(label_ids: 'vip')) }.to raise_error(Autonomia::Guide::Revisoes::Selecao::Recusado, /número/)
    end

    it 'diz o filtro que o CRM não lê' do
      expect { ids(cards(vendedor: '7')) }.to raise_error(Autonomia::Guide::Revisoes::Selecao::Recusado, /vendedor.*owner_id/)
    end
  end

  describe 'qualquer outra leitura' do
    let(:consulta) { instance_double(Autonomia::Guide::Consulta, parametros_recusados: nil) }

    before { allow(Autonomia::Guide::Consulta).to receive(:new).and_return(consulta) }

    it 'percorre as páginas e junta o número da conversa de cada item' do
      primeira, segunda = Array.new(2) { conversa }
      allow(consulta).to receive(:json) do |_recurso, _parametros, filtros|
        { 'payload' => { 1 => [{ 'id' => 9, 'conversation_id' => primeira.display_id }, { 'id' => 10 }], 2 => [{ 'id' => 11 }],
                         3 => [{ 'id' => 12, 'conversation' => { 'id' => segunda.display_id } }] }.fetch(filtros['page'], []) }
      end

      expect(ids({ recurso: 'calls', parametros: {} })).to contain_exactly(primeira.id, segunda.id)
    end

    it 'as conversas de um contato ou de uma empresa vêm todas, e não só as últimas que a tela mostra', :aggregate_failures do
      contato = create(:contact, account: account, company: create(:company, account: account))
      dele = Array.new(3) { conversa(contact: contato) }
      conversa
      allow(consulta).to receive(:json).and_return({ 'payload' => [{ 'id' => dele.last.display_id }] })

      { 'contacts/:contact_id/conversations' => { contact_id: contato.id }, 'relacionamentos/pessoas/:id/conversas' => { id: contato.id },
        'companies/:company_id/conversations' => { company_id: contato.company_id },
        'relacionamentos/empresas/:id/conversas' => { id: contato.company_id } }.each do |recurso, parametros|
        expect(ids({ recurso: recurso, parametros: parametros })).to match_array(dele.map(&:id))
      end
    end

    it 'o contato que a pessoa não pode abrir continua recusado' do
      allow(consulta).to receive(:json).and_raise(Autonomia::Guide::Consulta::Recusada, 'sem acesso ao contato')

      expect { ids({ recurso: 'contacts/:contact_id/conversations', parametros: { contact_id: 1 } }) }
        .to raise_error(Autonomia::Guide::Revisoes::Selecao::Recusado, 'sem acesso ao contato')
    end

    it 'o id de um relatório é do atendente, e não de uma conversa' do
      numero = conversa.display_id
      allow(consulta).to receive(:json).and_return([{ 'id' => numero, 'name' => 'Ana' }])

      expect(ids({ recurso: 'v2/reports/conversations', parametros: { type: 'agent' } })).to eq([])
    end

    it 'devolve o motivo quando a pessoa não tem acesso à leitura' do
      allow(consulta).to receive(:json).and_raise(Autonomia::Guide::Consulta::Recusada, 'sem acesso a calls')

      expect { ids({ recurso: 'calls', parametros: {} }) }.to raise_error(Autonomia::Guide::Revisoes::Selecao::Recusado, 'sem acesso a calls')
    end
  end

  it 'aceita as conversas que a IA já escolheu, pelo número da tela' do
    escolhida = conversa
    conversa
    selecao = Autonomia::Guide::Revisoes::Selecao.new(account: account, user: admin, params: { 'conversas' => [escolhida.display_id] })

    expect(selecao.ids).to eq([escolhida.id])
  end

  it 'recusa a lista de conversas sem número, em vez de ler a conta inteira', :aggregate_failures do
    conversa
    [[0], ['a da Ana'], [nil]].each do |numeros|
      expect { Autonomia::Guide::Revisoes::Selecao.new(account: account, user: admin, params: { 'conversas' => numeros }).ids }
        .to raise_error(Autonomia::Guide::Revisoes::Selecao::Recusado, /números das conversas/)
    end
  end

  it 'recusa o grupo que não é um objeto JSON com o recurso', :aggregate_failures do
    ['as perdidas', 'null', '[]', '{"parametros":{}}'].each do |grupo|
      expect { Autonomia::Guide::Revisoes::Selecao.new(account: account, user: admin, params: { grupo: grupo }).ids }
        .to raise_error(Autonomia::Guide::Revisoes::Selecao::Recusado, /objeto JSON/)
    end
  end

  it 'deixa o Current como estava' do
    Current.user = nil
    ids(lista(status: 'all'))

    expect(Current.user).to be_nil
  end
end
