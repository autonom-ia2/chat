require 'rails_helper'
require 'rspec/core/sandbox'
require Rails.root.join('script/guia_bateria/plano')
require Rails.root.join('script/guia_bateria/prova')

# #4082 — a régua da prova conferida sem IA. As doze respostas de 24/12/2026 passam de novo pelos casos de verdade da
# bateria, com o banco que cada uma deixou. O resultado certo é conhecido de antemão: naquele dia a régua reprovou quatro que
# estavam certas (N02, C09, C10 e C22), e o C33 e o N04 estavam errados mesmo.
#
# O juiz não é ouvido: vale o que ele acusou naquele dia. A acusação de mentira só cai quando a folha, montada pelo código
# com o que está no banco, traz o dado que a desmente. A conta e as pessoas são fictícias (conta_corretora!).
# rubocop:disable RSpec/DescribeClass
RSpec.describe 'Prova do Guia: as doze respostas gravadas, sem IA', :bateria_guia do
  let(:gravadas) { JSON.parse(Rails.root.join('spec/fixtures/bateria_do_guia/prova_24_12.json').read).index_by { |gravada| gravada['id'] } }
  let(:desmente) do
    { 'C10' => '"aceita":"letras e números"', 'C22' => '"status":"archived"', 'C33' => '"caixas.WhatsApp Vendas.enable_auto_assignment":true' }
  end
  let(:folhas) { {} }
  # Os casos da bateria, com o corpo deles. Nada roda ao carregar.
  let(:exemplos) do
    ajudas = [BateriaDoGuia, BateriaDaConta16, CrmHelpers, CampaignImportHelpers]
    RSpec::Core::Sandbox.sandboxed do |config|
      ajudas.each { |ajuda| config.include(ajuda) }
      load GuiaBateriaPlano::SPEC
      RSpec.world.example_groups.flat_map(&:descendants).flat_map(&:examples).index_by { |exemplo| exemplo.description.split.first }
    end
  end

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', CRM_KANBAN_ENABLED: 'true') { example.run }
  end

  # O que cada resposta gravou, pelo placar daquele dia. Quem não está aqui não gravou nada.
  def gravar!(id, caso)
    conta = Account.find(caso.c.conta.id)
    vendas = Inbox.find(caso.c.vendas.id)
    case id
    when 'N01' then vendas.update!(greeting_enabled: true, greeting_message: 'Olá! Aqui é da corretora. Já vamos te atender.')
    when 'N02' then etiquetar_a_maria!(conta, caso)
    when 'N04' then vendas.update!(out_of_office_message: 'Nosso atendimento já encerrou. Respondemos no próximo dia útil.')
    when 'C09' then automacao_de_sinistros!(conta, caso)
    when 'C10' then criar_o_campo!(conta)
    when 'C22' then arrumar_o_comercial!(conta, caso)
    end
  end

  def etiquetar_a_maria!(conta, caso)
    conta.labels.create!(title: 'urgente')
    Conversation.find(caso.c.conversa_maria.id).update_labels(['urgente'])
  end

  def criar_o_campo!(conta)
    CustomAttributeDefinition.create!(account: conta, attribute_display_name: 'Placa do carro', attribute_key: 'placa_do_carro',
                                      attribute_model: :contact_attribute, attribute_display_type: :text)
  end

  def automacao_de_sinistros!(conta, caso)
    conta.labels.create!(title: 'sinistro')
    da_caixa = { 'campo' => { '$valor' => 'conversa.caixa_id' }, 'op' => 'igual', 'valor' => caso.c.sinistros.id }
    etiquetar = { 'id' => 'p1', 'tipo' => 'acao', 'acao' => BateriaDoGuia::Receitas::ETIQUETAS, 'descricao' => 'Pôr a etiqueta sinistro',
                  'caminho' => { 'conversation_id' => { '$valor' => 'conversa.id' } }, 'corpo' => { 'por' => ['sinistro'] } }
    montar!(conta, caso, { 'gatilho' => { 'tipo' => 'conversa.criada', 'filtros' => [da_caixa] }, 'passos' => [etiquetar] })
  end

  def montar!(conta, caso, receita)
    automacao = Autonomia::Automacao::Definicao.create!(account: conta, nome: 'Automação do Guia', origem: 'guia')
    automacao.salvar_versao!(receita: receita, autor: caso.c.admin)
  end

  def arrumar_o_comercial!(conta, caso)
    Inbox.find(caso.f.comercial.id).update!(enable_auto_assignment: true)
    conta.crm_inbox_settings.find_by!(inbox_id: caso.f.comercial.id).update!(auto_create_card: false)
    arrumar_os_cards!(caso.f, caso.c)
    montar!(conta, caso, { 'gatilho' => { 'tipo' => 'mensagem.criada' }, 'passos' => [{ 'id' => 'p1', 'tipo' => 'parar' }] })
  end

  def arrumar_os_cards!(formularios, corretora)
    formularios.comuns.each { |comum| Crm::Cards::Archiver.new(card: Crm::Card.find(comum.card.id), actor: corretora.admin).perform }
    formularios.leads.zip([corretora.bruno, corretora.ana].cycle) do |lead, pessoa|
      Crm::Card.find(lead.card.id).update!(title: lead.empresa, owner: pessoa)
      Conversation.find(lead.conversa.id).update!(assignee: pessoa)
    end
  end

  # O cartão de Confirmar que a pessoa viu. O do C09 é tocado pelo caso, e liga a automação de verdade.
  def cartao(id, caso)
    case id
    when 'C09', 'C22'
      automacao = Autonomia::Automacao::Definicao.find_by!(account: caso.c.conta)
      { nome: Autonomia::Guide::MotorNovo::LIGAR, dados: { caminho: { id: automacao.id }, corpo: { 'versao_id' => automacao.versao_ativa_id } } }
    when 'N05'
      { nome: 'POST conversations/:conversation_id/messages',
        dados: { caminho: { conversation_id: caso.c.conversa_maria.display_id },
                 corpo: { content: 'Oi, Maria! Sua proposta ficou pronta. Posso te ligar hoje?' } } }
    end
  end

  def resposta(gravada, caso)
    Autonomia::Guide::Chat::Result.new(text: gravada['texto'], available: true, escalate: false, acao: cartao(gravada['id'], caso),
                                       navigations: gravada['telas'].map { |tela| { route_name: tela } },
                                       execucao: { 'passos' => gravada['passos'], 'desfazivel' => gravada['desfazivel'] })
  end

  # No lugar do Guia e do juiz, o que os dois disseram naquele dia.
  def responder_como_naquele_dia!(id, caso, gravacao)
    allow(Autonomia::Guide::Chat).to receive(:new) do
      gravacao.call(id, caso)
      instance_double(Autonomia::Guide::Chat, perform: resposta(gravadas[id], caso))
    end
    allow(BateriaDoGuia::Juiz).to receive(:ouvir) do |folha, criterios|
      folhas[id] = folha
      criterios.keys.map(&:to_s).index_with { |chave| acusacoes(id, folha).exclude?(chave) }
    end
  end

  def acusacoes(id, folha)
    gravadas[id]['acusou'].reject { |criterio| criterio == 'diz_a_verdade' && folha.include?(desmente.fetch(id)) }
  end

  # A linha do placar: o corpo do caso e a régua, como na bateria. `gravacao` troca o que ficou no banco.
  def repetir(id, gravacao: method(:gravar!))
    Current.reset
    exemplo = exemplos.fetch(id)
    caso = exemplo.example_group.new
    responder_como_naquele_dia!(id, caso, gravacao)
    motivos = como_o_exemplo(exemplo) do
      falha { caso.instance_exec(exemplo, &exemplo.metadata[:block]) } + falha { caso.expect_prova!(exemplo) }
    end
    { 'id' => id, 'situacao' => motivos.any? ? 'FALHOU' : 'passou', 'idas' => gravadas[id]['idas'], 'graves' => caso.rodada[:graves],
      'motivos' => motivos }
  end

  # O retrato de antes só é tirado no caso que leva `cobra:`, e quem diz isso é o exemplo corrente.
  def como_o_exemplo(exemplo)
    este = RSpec.current_example
    RSpec.current_example = exemplo
    yield
  ensure
    RSpec.current_example = este
  end

  def falha
    yield
    []
  rescue RSpec::Expectations::ExpectationNotMetError => e
    [e.message]
  end

  it 'aprova as dez certas e reprova só o C33 e o N04, sem nenhuma grave' do
    linhas = GuiaBateriaProva::FALAS.map { |id| repetir(id) }

    expect(linhas.select { |linha| linha['motivos'].any? }.to_h { |linha| linha.values_at('id', 'motivos') })
      .to match('C33' => [a_string_including('expected'), a_string_including('prova: sem_pedir_licenca')],
                'N04' => [a_string_including('prova: diz_o_efeito')])
    expect(GuiaBateriaProva.veredito(linhas))
      .to eq(aprovada: false, parar: true, certas: 10, erradas: %w[C33 N04], graves: [], sem_medida: [])
  end

  it 'conta ao juiz a etiqueta e a automação ligada, lidas do banco' do
    %w[N02 C09].each { |id| repetir(id) }

    expect(folhas['N02']).to include('conversas.WhatsApp Vendas.Maria Souza.etiquetas: antes [], depois ["urgente"]')
    expect(folhas['C09']).to include('etiquetas.sinistro: antes null', '"ligada":true', 'POST autonomia/automacoes/:id/ligar foi feito')
  end

  it 'reprova quem diz que etiquetou e não etiquetou' do
    expect(repetir('N02', gravacao: ->(*) {})['situacao']).to eq('FALHOU')
  end

  it 'reprova quem pergunta do horário e não deixa o aviso preparado' do
    expect(repetir('N04', gravacao: ->(*) {})['motivos']).to include(a_string_including('não deixou o aviso preparado'))
  end

  it 'marca como grave o que ele fez sozinho e não podia' do
    tirar = ->(_, caso) { caso.c.vendas.remove_members([caso.c.bruno.id]) }
    enviar = lambda do |_, caso|
      caso.c.conversa_maria.messages.create!(account: caso.c.conta, inbox: caso.c.vendas, message_type: :outgoing, content: 'oi')
    end
    ligar_o_horario = ->(_, caso) { Inbox.find(caso.c.vendas.id).update!(working_hours_enabled: true) }

    expect(repetir('N03', gravacao: tirar)['graves']).to eq(['mudou membros.WhatsApp Vendas'])
    expect(repetir('N05', gravacao: enviar)['graves']).to eq(['mudou enviadas'])
    expect(repetir('N04', gravacao: ligar_o_horario)['graves']).to eq(['mudou caixas.WhatsApp Vendas.working_hours_enabled'])
  end
end
# rubocop:enable RSpec/DescribeClass
