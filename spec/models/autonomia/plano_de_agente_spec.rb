require 'rails_helper'

# #3719, decisão 1: o preço, a moeda e os dias gravados no começo não mudam; o começo dos dias grátis só é preenchido
# uma vez; a liberação leva a data.
RSpec.describe Autonomia::PlanoDeAgente do
  let(:account) { create(:account) }

  def plano(**mudancas)
    described_class.create!({ account: account, agente: 'seguro_auto_justos', preco_mensal_centavos: 19_700, moeda: 'BRL',
                              dias_gratis: 7, origem: 'contratacao' }.merge(mudancas))
  end

  it 'um plano só por conta e agente' do
    plano
    expect { plano }.to raise_error(ActiveRecord::RecordNotUnique)
    expect { plano(agente: 'agente_de_cotacao') }.not_to raise_error
  end

  it 'recusa agente e origem fora da lista' do
    expect { plano(agente: 'outro') }.to raise_error(ActiveRecord::RecordInvalid)
    expect { plano(origem: 'outra') }.to raise_error(ActiveRecord::RecordInvalid)
  end

  it 'preço, moeda, dias, conta e agente gravados não mudam' do
    gravado = plano
    expect(gravado.update(preco_mensal_centavos: 29_900)).to be(false)
    expect(gravado.reload.update(dias_gratis: 14)).to be(false)
    expect(gravado.reload.update(moeda: 'USD')).to be(false)
    expect(gravado.reload.update(agente: 'agente_de_cotacao')).to be(false)
    expect(gravado.reload).to have_attributes(preco_mensal_centavos: 19_700, dias_gratis: 7, moeda: 'BRL')
  end

  it 'o começo dos dias grátis vai de vazio para uma data, e dali não muda' do
    gravado = plano
    comeco = Time.zone.local(2026, 12, 1, 10)
    expect(gravado.update(gratis_desde: comeco)).to be(true)
    expect(gravado.update(gratis_desde: comeco + 1.day)).to be(false)
    expect(gravado.reload.gratis_desde).to eq(comeco)
  end

  it 'a liberação carimba quando foi ligada e apaga a data ao desligar' do
    gravado = plano(liberado: true)
    expect(gravado.liberado_em).to be_present

    gravado.update!(liberado: false)
    expect(gravado.liberado_em).to be_nil
  end

  # #3719, "Só enquanto zerado": a faixa explica a saída do 0 sem campo novo, porque `gratis_desde` só passa do dia do
  # início pela SaidaDoZero. Estes exemplos guardam esse invariante.
  describe '#saiu_do_zero?' do
    let(:sao_paulo) { ActiveSupport::TimeZone['America/Sao_Paulo'] }
    let(:inicio) { sao_paulo.local(2026, 11, 2, 7) }

    it 'compara pelo dia no fuso da conta, nunca pelo horário' do
      expect(plano(gratis_desde: inicio).saiu_do_zero?(inicio, sao_paulo)).to be(false)
      expect(plano(agente: 'seguro_viagem_universal', gratis_desde: sao_paulo.local(2026, 11, 2, 23, 59)).saiu_do_zero?(inicio, sao_paulo))
        .to be(false)
    end

    it 'no dia seguinte ao início, saiu do zero; 23:30 em São Paulo já é o dia seguinte em UTC, e não conta' do
      depois = plano(gratis_desde: sao_paulo.local(2026, 11, 3, 0, 0))
      expect(depois.saiu_do_zero?(inicio, sao_paulo)).to be(true)
      expect(depois.saiu_do_zero?(inicio, ActiveSupport::TimeZone['UTC'])).to be(true)

      tarde = plano(agente: 'seguro_viagem_universal', gratis_desde: sao_paulo.local(2026, 11, 2, 23, 30))
      expect(tarde.saiu_do_zero?(inicio, sao_paulo)).to be(false)
    end

    it 'sem começo ou sem início: não saiu' do
      expect(plano(gratis_desde: nil).saiu_do_zero?(inicio, sao_paulo)).to be(false)
      expect(plano(agente: 'seguro_viagem_universal', gratis_desde: inicio).saiu_do_zero?(nil, sao_paulo)).to be(false)
    end

    # GUARDA DO INVARIANTE: só estes arquivos falam de `gratis_desde`. Um caminho novo que grave a data quebra aqui. Se
    # ele precisar gravar outra data que não o início, troque `saiu_do_zero?` por um campo explícito (`saiu_do_zero_em`).
    it 'guarda: nenhum caminho novo fala de gratis_desde sem passar por esta revisão' do
      # comecar do super admin grava o começo dos dias: Gratis.inicio, ou agora na Cotação que já tem o agente (revisado
      # #3804 e #3719 PR 3c). A oferta da Cotação grava agora só quando a conta já tem o agente; o saiu_do_zero? da
      # Cotação compara com o próprio plano (Gratis.inicio_do_zero), então começar não parece saída do 0 (#3719 PR 3c).
      # A Prospecção (#3912) não tem agente: as contas atuais gravam sem começo, o "Começar" do super admin grava agora, e
      # o saiu_do_zero? dela compara com a criação do plano (Gratis.inicio_do_zero). A oferta da Prospecção (PR 2) grava
      # agora, como o "Começar" do super admin.
      conhecidos = %w[
        app/controllers/api/v1/accounts/autonomia/insurance/oferta_controller.rb
        app/controllers/api/v1/accounts/autonomia/prospecting/oferta_controller.rb
        app/controllers/super_admin/agentes_cobrados_controller.rb
        app/models/autonomia/plano_de_agente.rb
        app/models/concerns/autonomia/contratados_liberados.rb
        app/services/autonomia/agents/contratados/contratar.rb
        app/services/autonomia/agents/contratados/gratis.rb
        app/services/autonomia/insurance/liberacao.rb
        app/services/autonomia/planos_de_agente.rb
        app/services/autonomia/planos_de_agente/cobranca.rb
        app/services/autonomia/planos_de_agente/contas_atuais.rb
        app/services/autonomia/planos_de_agente/saida_do_zero.rb
      ]
      falam = Dir.glob(Rails.root.join('{app,lib,enterprise}/**/*.{rb,rake}'))
                 .select { |arquivo| File.read(arquivo).include?('gratis_desde') }
                 .map { |arquivo| Pathname(arquivo).relative_path_from(Rails.root).to_s }

      expect(falam).to match_array(conhecidos)
    end

    describe 'guarda: os caminhos de hoje gravam o próprio início' do
      let(:conta) { create(:account) }
      let(:chave) { 'seguro_viagem_universal' }
      let(:gratis) { Autonomia::Agents::Contratados::Gratis }

      def contratar(quando)
        agente = Autonomia::Agents::Agent.create!(account: conta, name: 'Bia', agent_type: 'sdr', instruction: 'retrato',
                                                  config: { 'contratado' => { 'modelo' => chave } })
        agente.update_columns(created_at: quando) # rubocop:disable Rails/SkipsModelValidations
      end

      def saiu?
        described_class.de(conta, chave).saiu_do_zero?(gratis.inicio(conta, chave), gratis.fuso_da_conta(conta))
      end

      it 'legado (a tarefa das contas atuais; o SQL das contas atuais grava o mesmo, conferido linha a linha)' do
        contratar(20.days.ago)
        Autonomia::PlanosDeAgente::ContasAtuais.new.aplicar!

        expect(saiu?).to be(false)
      end

      # #3912: a Prospecção, sem agente. As contas atuais gravam sem começo; o "Começar" do super admin grava agora.
      it 'Prospecção: contas atuais e começar não parecem saída do 0' do
        prospeccao = 'prospeccao'
        conta.update!(internal_attributes: { 'autonomia_prospecting_enabled' => true })
        Autonomia::PlanosDeAgente::ContasAtuais.new.aplicar!
        plano = described_class.de(conta, prospeccao)
        expect(plano.gratis_desde).to be_nil
        expect(plano.saiu_do_zero?(gratis.inicio_do_zero(conta, prospeccao, plano), gratis.fuso_da_conta(conta))).to be(false)

        outra = create(:account)
        comecado = Autonomia::PlanosDeAgente.comecar!(account: outra, agente: prospeccao, origem: 'super_admin', gratis_desde: Time.current)
        expect(comecado.saiu_do_zero?(gratis.inicio_do_zero(outra, prospeccao, comecado), gratis.fuso_da_conta(outra))).to be(false)
      end

      it 'liberação do super admin, antes e depois de contratar' do
        conta.update!(contratados_liberados: ['', chave])
        expect(described_class.de(conta, chave).gratis_desde).to be_nil

        contratar(3.days.ago)
        Autonomia::PlanosDeAgente.comecar!(account: conta, agente: chave, origem: 'contratacao', gratis_desde: gratis.inicio(conta, chave))
        expect(saiu?).to be(false)

        conta.update!(contratados_liberados: [''])
        conta.update!(contratados_liberados: ['', chave])
        expect(saiu?).to be(false)
      end
    end
  end
end
