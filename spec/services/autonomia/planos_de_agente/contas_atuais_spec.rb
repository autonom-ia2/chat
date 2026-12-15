require 'rails_helper'

# #3719, decisão 4: as contas de hoje ganham o plano sem mudar de comportamento. Nenhuma conta pausa, nenhum aceite é
# gravado, e rodar de novo não muda nada.
RSpec.describe Autonomia::PlanosDeAgente::ContasAtuais do
  let(:tarefa) { described_class.new }
  let(:universal) { 'seguro_viagem_universal' }
  let(:justos) { 'seguro_auto_justos' }
  let(:config) { Autonomia::PrecosDosAgentes::CONFIG }

  let(:com_cotacao) { create(:account, internal_attributes: { 'autonomia_insurance_enabled' => true }) }
  let(:cotacao_desligada) { create(:account, internal_attributes: { 'autonomia_insurance_enabled' => false }) }
  let(:liberada) { create(:account) }
  let(:no_gratis) { create(:account) }
  let(:em_pausa) { create(:account) }
  let(:sem_nada) { create(:account) }

  after { GlobalConfig.clear_cache(config) }

  def contratado(conta, modelo, quando)
    agente = Autonomia::Agents::Agent.create!(account: conta, name: 'Bia', agent_type: 'sdr', instruction: 'retrato',
                                              config: { 'contratado' => { 'modelo' => modelo } })
    agente.update_columns(created_at: quando) # rubocop:disable Rails/SkipsModelValidations
    agente
  end

  def situacoes
    [[no_gratis, universal], [em_pausa, justos], [liberada, universal], [liberada, justos]].map do |conta, modelo|
      Autonomia::Agents::Contratados::Gratis.estado(conta.reload, modelo).situacao
    end
  end

  before do
    cotacao = Autonomia::Agents::Agent.create!(account: com_cotacao, name: 'Duda', agent_type: 'insurance_quote')
    cotacao.update_columns(created_at: 40.days.ago) # rubocop:disable Rails/SkipsModelValidations
    cotacao_desligada
    Autonomia::Agents::Contratados::Liberacao.atribuir(liberada, [universal])
    liberada.save!
    contratado(liberada, universal, 60.days.ago)
    contratado(no_gratis, universal, 2.days.ago)
    antigo = contratado(em_pausa, justos, 20.days.ago)
    Autonomia::Agents::SoftDelete.new(agent: antigo, actor: nil).perform
    contratado(em_pausa, justos, 1.day.ago)
    sem_nada
    # Um preço novo na instalação não vale para quem já estava nos dias grátis: o plano grava o que a tela mostrava.
    InstallationConfig.create!(name: config, value: { justos => { 'preco_mensal_centavos' => 39_900, 'dias_gratis' => 30 } })
    GlobalConfig.clear_cache(config)
  end

  it 'a prévia conta sem gravar nada' do
    expect(tarefa.previa).to eq('novos' => 4, 'ja_existiam' => 0, 'liberados' => 2,
                                'por_agente' => { 'agente_de_cotacao' => 1, universal => 2, justos => 1 })
    expect(Autonomia::PlanoDeAgente.count).to eq(0)
  end

  it 'grava o plano de cada conta, sem mudar a situação de nenhuma' do
    antes = situacoes
    expect(antes).to eq(%w[gratis pausado liberado gratis])

    expect(tarefa.aplicar!).to eq('gravados' => 4, 'ja_existiam' => 0)

    expect(situacoes).to eq(antes)
    expect(Autonomia::PlanoDeAgente.pluck(:account_id, :agente)).to contain_exactly(
      [com_cotacao.id, 'agente_de_cotacao'], [liberada.id, universal], [no_gratis.id, universal], [em_pausa.id, justos]
    )
    expect(Autonomia::PlanoDeAgente.distinct.pluck(:origem)).to eq(['legado'])
  end

  it 'o preço, os dias, o começo e a liberação de cada plano gravado' do
    tarefa.aplicar!

    planos = Autonomia::PlanoDeAgente.all.index_by { |plano| [plano.account_id, plano.agente] }
    expect(planos[[com_cotacao.id, 'agente_de_cotacao']]).to have_attributes(
      liberado: true, preco_mensal_centavos: 49_700, dias_gratis: 7,
      gratis_desde: Autonomia::Agents::Agent.where(account_id: com_cotacao.id).minimum(:created_at)
    )
    expect(planos[[liberada.id, universal]]).to have_attributes(liberado: true, preco_mensal_centavos: 19_700)
    expect(planos[[no_gratis.id, universal]]).to have_attributes(liberado: false, preco_mensal_centavos: 19_700, dias_gratis: 7,
                                                                 gratis_desde: Autonomia::Agents::Contratados::Gratis.inicio(no_gratis, universal))
    # O começo é o do primeiro contratado, o apagado incluído; preço e dias de antes, não os novos da instalação.
    expect(planos[[em_pausa.id, justos]]).to have_attributes(liberado: false, preco_mensal_centavos: 19_700, dias_gratis: 7,
                                                             gratis_desde: Autonomia::Agents::Contratados::Gratis.inicio(em_pausa, justos))
  end

  it 'não grava nada além dos planos: nem aceite, nem a marca das contas' do
    marcas = Account.order(:id).pluck(:id, :internal_attributes)

    tarefa.aplicar!

    expect(Account.order(:id).pluck(:id, :internal_attributes)).to eq(marcas)
    expect(Autonomia::PlanoDeAgente.column_names).to match_array(
      %w[id account_id agente preco_mensal_centavos moeda dias_gratis gratis_desde liberado liberado_em origem created_at updated_at]
    )
  end

  it 'idempotente: rodar de novo não grava nem muda nada' do
    tarefa.aplicar!
    retrato = Autonomia::PlanoDeAgente.order(:id).map(&:attributes)

    expect(described_class.new.aplicar!).to eq('gravados' => 0, 'ja_existiam' => 4)
    expect(described_class.new.previa).to include('novos' => 0, 'ja_existiam' => 4)
    expect(Autonomia::PlanoDeAgente.order(:id).map(&:attributes)).to eq(retrato)
  end

  it 'relê a liberação na hora de gravar: o que o super admin mudou depois da lista vale' do
    lista = tarefa.candidatos
    allow(tarefa).to receive(:candidatos).and_return(lista)
    Autonomia::Agents::Contratados::Liberacao.atribuir(liberada, [])
    liberada.save!
    Autonomia::Insurance::Config.disable_for!(com_cotacao)

    tarefa.aplicar!

    expect(Autonomia::PlanoDeAgente.de(liberada, universal)).to have_attributes(liberado: false)
    expect(Autonomia::PlanoDeAgente.de(com_cotacao, 'agente_de_cotacao')).to be_nil
  end

  it 'o plano que já existia (a conta contratou depois do deploy) fica como está' do
    existente = Autonomia::PlanoDeAgente.create!(account: no_gratis, agente: universal, preco_mensal_centavos: 24_900, moeda: 'BRL',
                                                 dias_gratis: 7, gratis_desde: 2.days.ago, origem: 'contratacao')

    expect(tarefa.aplicar!).to eq('gravados' => 3, 'ja_existiam' => 1)
    expect(existente.reload).to have_attributes(preco_mensal_centavos: 24_900, origem: 'contratacao')
  end

  # #3912, decisão 2: quem já usa a Prospecção (a marca do super admin) ganha o plano liberado, sem começo e sem mudar
  # nada para a conta.
  describe 'a Prospecção' do
    let(:com_prospeccao) { create(:account, internal_attributes: { 'autonomia_prospecting_enabled' => true }) }
    let(:prospeccao_desligada) { create(:account, internal_attributes: { 'autonomia_prospecting_enabled' => false }) }

    before do
      com_prospeccao
      prospeccao_desligada
    end

    it 'a prévia conta a conta com a marca, e gravar dá o plano legado liberado' do
      expect(tarefa.previa['por_agente']).to include('prospeccao' => 1)
      expect(Autonomia::Agents::Contratados::Gratis.estado(com_prospeccao, 'prospeccao').situacao).to eq('liberado')

      tarefa.aplicar!

      expect(Autonomia::PlanoDeAgente.where(agente: 'prospeccao').pluck(:account_id)).to eq([com_prospeccao.id])
      expect(Autonomia::PlanoDeAgente.de(com_prospeccao, 'prospeccao')).to have_attributes(
        liberado: true, origem: 'legado', preco_mensal_centavos: 4_700, dias_gratis: 7, gratis_desde: nil
      )
      expect(Autonomia::Agents::Contratados::Gratis.estado(com_prospeccao.reload, 'prospeccao').situacao).to eq('liberado')
    end

    it 'relê a marca na hora de gravar: desligada depois da lista, não grava' do
      lista = tarefa.candidatos
      allow(tarefa).to receive(:candidatos).and_return(lista)
      Autonomia::Prospecting::Config.disable_for!(com_prospeccao)

      tarefa.aplicar!

      expect(Autonomia::PlanoDeAgente.de(com_prospeccao, 'prospeccao')).to be_nil
    end
  end
end
