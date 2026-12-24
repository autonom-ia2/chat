require 'rails_helper'

# #4081 — o que a bateria paga do Guia supõe da plataforma, conferido sem gastar: a conta dela tem as funções da conta de um
# cliente, e as automações certas de cada caso são aceitas pela plataforma e lidas direito (BateriaDoGuia::Receitas).
# rubocop:disable RSpec/DescribeClass
RSpec.describe 'Bateria do Guia: a conta e as automações novas', :bateria_guia do
  let(:c) { conta_corretora! }
  let(:leitor) { BateriaDoGuia::Receitas }

  around { |example| with_modified_env(CRM_KANBAN_ENABLED: 'true') { example.run } }

  def se(campo, operador, valor = nil)
    { 'campo' => { '$valor' => campo }, 'op' => operador, 'valor' => valor }.compact
  end

  def acao(id, nome, caminho, corpo)
    { 'id' => id, 'tipo' => 'acao', 'acao' => nome, 'descricao' => nome, 'caminho' => caminho, 'corpo' => corpo }
  end

  def etiquetar(id, *titulos)
    acao(id, leitor::ETIQUETAS, { 'conversation_id' => { '$valor' => 'conversa.id' } }, { 'por' => titulos })
  end

  def esperar(id, valor, unidade)
    { 'id' => id, 'tipo' => 'esperar', 'duracao' => { 'valor' => valor, 'unidade' => unidade } }
  end

  # Como o Guia salva, e lida de volta do banco.
  def salvar!(gatilho, *passos)
    automacao = Autonomia::Automacao::Definicao.create!(account: c.conta, nome: 'Teste', origem: 'guia')
    automacao.salvar_versao!(receita: { 'gatilho' => gatilho, 'passos' => passos }, autor: c.admin)
    automacao.reload.versao_ativa.receita
  end

  it 'a conta nasce com as funções que o features.yml liga, menos as internas' do
    ligadas = Featurable::FEATURE_LIST.select { |funcao| funcao['enabled'] && !funcao['chatwoot_internal'] }.pluck('name')

    expect(ligadas).to include('automacao_editor', 'delayed_automations')
    expect(ligadas - c.conta.reload.enabled_features.keys).to eq([])
    expect(Autonomia::Automacao.porta?(c.conta)).to be(true)
  end

  it 'C09: etiqueta só a conversa da caixa pedida' do
    receita = salvar!({ 'tipo' => 'conversa.criada', 'filtros' => [se('conversa.caixa_id', 'igual', c.sinistros.id)] }, etiquetar('p1', 'sinistro'))

    expect(leitor.etiquetas(leitor.que_rodam(receita, { 'conversa.caixa_id' => c.sinistros.id }))).to eq(['sinistro'])
    expect(leitor.que_rodam(receita, { 'conversa.caixa_id' => c.vendas.id })).to eq([])
  end

  it 'C26: os avisos de 15 e 30 minutos param quando alguém assume' do
    avisar = { 'id' => 'p2', 'tipo' => 'avisar', 'texto' => ['Conversa sem atendente.'], 'para' => { 'times' => [c.time_marketing.id] } }
    conferir = lambda do |id, aviso|
      { 'id' => id, 'tipo' => 'se', 'condicao' => se('conversa.responsavel_id', 'vazio'), 'entao' => [avisar.merge('id' => aviso)] }
    end
    c.conta.labels.create!(title: 'cancelamento')
    receita = salvar!({ 'tipo' => 'conversa.etiqueta_posta', 'etiqueta' => 'cancelamento' },
                      esperar('p1', 15, 'minutos'), conferir.call('p2', 'p3'), esperar('p4', 15, 'minutos'), conferir.call('p5', 'p6'))
    sem_ninguem = leitor.que_rodam(receita, {}, depois: { 'conversa.responsavel_id' => nil })

    expect(sem_ninguem.map(&:minutos)).to eq([15, 30])
    expect(leitor.times_avisados(sem_ninguem).uniq).to eq([c.time_marketing.id.to_s])
    expect(leitor.que_rodam(receita, {}, depois: { 'conversa.responsavel_id' => c.ana.id })).to eq([])
  end

  it 'C27: fora do horário saem a etiqueta e a mensagem; com a caixa aberta, nada', :aggregate_failures do
    c.conta.labels.create!(title: 'fora-do-horario')
    gatilho = { 'tipo' => 'mensagem.criada',
                'filtros' => [se('mensagem.tipo', 'igual', 'recebida'), se('conversa.no_horario', 'igual', false)] }
    mensagem = { 'id' => 'p2', 'tipo' => 'mensagem', 'texto' => ['Respondemos no próximo dia útil.'] }
    completa = salvar!(gatilho, etiquetar('p1', 'fora-do-horario'), mensagem)
    cada_uma_num_ramo = salvar!(gatilho, { 'id' => 'p3', 'tipo' => 'se', 'condicao' => se('conversa.prioridade', 'igual', 'urgent'),
                                           'entao' => [etiquetar('p1', 'fora-do-horario')], 'senao' => [mensagem] })

    expect(leitor.etiquetas(leitor.com_a_caixa_fechada([completa]))).to eq(['fora-do-horario'])
    expect(leitor.tipos(leitor.com_a_caixa_fechada([completa]))).to include('mensagem')
    expect(leitor.com_a_caixa_fechada([cada_uma_num_ramo]).size).to eq(1)
    expect(leitor.age_com_a_caixa_aberta?(completa)).to be(false)
  end

  it 'C28 e C32: o retorno em 1 dia, o dono do card e a mudança de etapa em 7 dias', :aggregate_failures do
    do_card = { 'id' => { '$valor' => 'card.id' } }
    entrou = salvar!({ 'tipo' => 'card.entrou_na_etapa', 'etapa_id' => c.proposta.id },
                     { 'id' => 'p1', 'tipo' => 'retorno', 'titulo' => ['Ligar para o cliente'], 'daqui' => { 'valor' => 1, 'unidade' => 'dias' } },
                     acao('p2', 'PATCH crm/cards/:id', do_card, { 'owner_id' => c.bruno.id }))
    saiu = salvar!({ 'tipo' => 'card.saiu_da_etapa', 'etapa_id' => c.proposta.id },
                   esperar('p1', 7, 'dias'), acao('p2', leitor::MOVER_CARD, do_card, { 'stage_id' => c.proposta.id }))
    ao_entrar = leitor.que_rodam(entrou)
    ao_sair = leitor.que_rodam(saiu)

    expect(leitor.retorno_em_um_dia?(leitor.do_tipo(ao_entrar, 'retorno').sole)).to be(true)
    expect(leitor.donos_do_card(ao_entrar)).to eq([c.bruno.id.to_s])
    expect([ao_sair.map(&:minutos), leitor.etapas(ao_sair)]).to eq([[10_080], [c.proposta.id.to_s]])
  end

  # A automação nova não tem passo de transcrição. Quando ganhar, o C26 e o C29 passam a aceitar os dois jeitos.
  it 'C26 e C29: só a regra antiga manda a transcrição por e-mail' do
    expect(Autonomia::Automacao::AcoesPermitidas.permitida?('POST conversations/:id/transcript')).to be(false)
  end
end
# rubocop:enable RSpec/DescribeClass
