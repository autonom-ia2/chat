require 'rails_helper'

# #3719 PR 3a — o Agente de Cotação na regra dos dias grátis, a marca do super admin como liberação sem cobrança, o
# bloqueio (o freio na hora) e a decisão 16 (o que começou antes da pausa ou do bloqueio ainda é entregue).
# CAMINHO DO DINHEIRO E DO ATENDIMENTO: conta antiga nunca para no deploy; bloqueada para na hora.
RSpec.describe 'Agente de Cotação cobrado' do # rubocop:disable RSpec/DescribeClass
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: nil) }
  let(:agent_bot) { create(:agent_bot, account: account) }
  let(:gratis) { Autonomia::Agents::Contratados::Gratis }
  let(:config) { Autonomia::Insurance::Config }
  let(:operate) { Autonomia::Agents::Operate }
  let(:chave) { Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO }
  let(:sao_paulo) { ActiveSupport::TimeZone['America/Sao_Paulo'] }
  # 07:00 de 02/11 em São Paulo; com 7 dias grátis, o último é 09/11 e a pausa começa à meia-noite de 10/11.
  let(:comeco) { Time.zone.local(2026, 11, 2, 10, 0, 0) }
  let(:meia_noite_da_pausa) { sao_paulo.local(2026, 11, 10) }

  around { |example| with_modified_env(INSURANCE_QUOTING_ENABLED: 'true') { example.run } }

  before { allow(Autonomia::Agents::Config).to receive(:enabled?).and_return(true) }

  def cotacao(quando: comeco)
    agente = Autonomia::Agents::Agent.create!(account: account, name: 'Lia', agent_type: 'insurance_quote', status: :active,
                                              enabled: true)
    agente.update_columns(created_at: quando) # rubocop:disable Rails/SkipsModelValidations
    agente
  end

  def ligar(agente)
    Autonomia::Agents::AgentInbox.create!(agent: agente, inbox: inbox, account: account, agent_bot: agent_bot)
  end

  # O plano da oferta (3b): nasce antes do agente, sem liberação, contando do primeiro agente da Cotação.
  def plano_da_oferta(desde: comeco)
    Autonomia::PlanosDeAgente.comecar!(account: account, agente: chave, origem: 'oferta', gratis_desde: desde)
  end

  describe 'a chave do plano (Gratis.chave_do)' do
    it 'a Cotação é agente_de_cotacao; o contratado é o modelo; o agente comum não tem' do
      comum = Autonomia::Agents::Agent.create!(account: account, name: 'Ana', agent_type: 'custom', instruction: 'x')

      expect(gratis.chave_do(cotacao)).to eq('agente_de_cotacao')
      expect(gratis.chave_do(comum)).to be_nil
      expect(gratis.chave_do(nil)).to be_nil
    end
  end

  describe 'a conta de antes da oferta (decisão 4)' do
    it 'sem plano e sem marca, 30 dias depois, segue atendendo' do
      vinculo = ligar(cotacao)

      travel_to(comeco + 30.days) do
        expect(gratis.pausado?(vinculo.agent)).to be(false)
        expect(operate.authorized_agent_inbox(conversation)).to eq(vinculo)
      end
    end

    it 'com a marca e sem plano, é liberada' do
      vinculo = ligar(cotacao)
      config.enable_for!(account)

      travel_to(comeco + 30.days) do
        expect(gratis.estado(account, chave)).to have_attributes(situacao: 'liberado')
        expect(operate.authorized_agent_inbox(conversation)).to eq(vinculo)
      end
    end

    it 'com a marca ligada pelo super admin: o plano nasce liberado e, 30 dias depois, segue atendendo' do
      vinculo = ligar(cotacao)
      Autonomia::Insurance::Liberacao.mudar!(account, true)

      plano = Autonomia::PlanoDeAgente.de(account, chave)
      expect(plano).to have_attributes(liberado: true, origem: 'super_admin', gratis_desde: comeco)
      travel_to(comeco + 30.days) { expect(operate.authorized_agent_inbox(conversation)).to eq(vinculo) }
    end
  end

  describe 'o plano da Cotação' do
    it 'os dias grátis contam do primeiro agente da Cotação, apagados inclusive' do
      primeiro = cotacao(quando: comeco - 3.days)
      primeiro.update_columns(deleted_at: comeco) # rubocop:disable Rails/SkipsModelValidations
      cotacao

      expect(gratis.inicio(account, chave)).to eq(comeco - 3.days)
    end

    it 'vencidos os dias grátis sem aceite, pausa à meia-noite do dia seguinte ao último' do
      plano_da_oferta
      vinculo = ligar(cotacao)

      travel_to(meia_noite_da_pausa - 1.second) { expect(operate.authorized_agent_inbox(conversation)).to eq(vinculo) }
      travel_to(meia_noite_da_pausa + 1.hour) do
        expect(gratis.pausado_desde(vinculo.agent)).to eq(meia_noite_da_pausa)
        expect(operate.authorized_agent_inbox(conversation)).to be_nil
      end
    end

    it 'tirar a liberação do super admin: a conta passa a seguir o plano (aqui, já vencido: pausa)' do
      ligar(cotacao)
      Autonomia::Insurance::Liberacao.mudar!(account, true)
      Autonomia::Insurance::Liberacao.mudar!(account, false)

      expect(config.account_enabled?(account.reload)).to be(false)
      expect(Autonomia::PlanoDeAgente.de(account, chave).liberado?).to be(false)
      travel_to(comeco + 30.days) { expect(operate.authorized_agent_inbox(conversation)).to be_nil }
    end

    it 'decisão 16: a cotação pedida 1 minuto antes da pausa é entregue; a pedida depois, não' do
      plano_da_oferta
      vinculo = ligar(cotacao)

      travel_to(meia_noite_da_pausa + 1.hour) do
        expect(operate.authorized_agent_inbox(conversation, iniciado_em: meia_noite_da_pausa - 1.minute)).to eq(vinculo)
        expect(operate.authorized_agent_inbox(conversation, iniciado_em: meia_noite_da_pausa + 1.minute)).to be_nil
      end
    end
  end

  describe 'o bloqueio' do
    it 'a conta com a marca, bloqueada, não cota; desbloqueada, volta liberada' do
      vinculo = ligar(cotacao)
      config.enable_for!(account)
      config.bloquear!(account)

      expect(config.enabled?(account)).to be(false)
      # #3719 PR 3c: a página continua abrindo, para dizer que a Cotação está suspensa e com quem falar.
      expect(config.pagina?(account)).to be(true)
      expect(operate.authorized_agent_inbox(conversation)).to be_nil

      config.desbloquear!(account)
      expect(config.enabled?(account)).to be(true)
      expect(gratis.estado(account, chave)).to have_attributes(situacao: 'liberado')
      expect(operate.authorized_agent_inbox(conversation)).to eq(vinculo)
    end

    it 'vale também com o plano e sem a marca' do
      ligar(cotacao)
      plano_da_oferta
      expect(config.enabled?(account)).to be(true)

      config.bloquear!(account)
      expect(config.enabled?(account)).to be(false)
      expect(operate.authorized_agent_inbox(conversation)).to be_nil
    end

    it 'decisão 16: a cotação pedida 1 minuto antes do bloqueio é entregue; a pedida depois, não' do
      vinculo = ligar(cotacao)
      config.enable_for!(account)
      bloqueio = Time.current.beginning_of_minute
      config.bloquear!(account, agora: bloqueio)

      expect(config.bloqueada_em(account)).to eq(bloqueio)
      expect(operate.authorized_agent_inbox(conversation, iniciado_em: bloqueio - 1.minute)).to eq(vinculo)
      expect(operate.authorized_agent_inbox(conversation, iniciado_em: bloqueio + 1.minute)).to be_nil
      # A entrega por evento (EventoJob e ResponderAoEvento) confere pelo eligible_agent_inbox, com o mesmo começo.
      expect(operate.eligible_agent_inbox(conversation, iniciado_em: bloqueio - 1.minute)).to eq(vinculo)
      expect(operate.eligible_agent_inbox(conversation)).to be_nil
    end

    it 'não para outro agente da conta' do
      comum = Autonomia::Agents::Agent.create!(account: account, name: 'Ana', agent_type: 'custom', status: :active,
                                               enabled: true, instruction: 'Atenda.')
      vinculo = ligar(comum)
      config.bloquear!(account)

      expect(operate.authorized_agent_inbox(conversation)).to eq(vinculo)
    end

    it 'a conversa vai para a equipe com a nota da Cotação bloqueada, uma vez' do
      ligar(cotacao)
      config.enable_for!(account)
      config.bloquear!(account)

      expect(Autonomia::Agents::Contratados::AvisoDaPausa.postar(conversation)).to be(true)
      Autonomia::Agents::Contratados::AvisoDaPausa.postar(conversation)
      notas = conversation.messages.where(private: true)
      expect(notas.sole.content).to eq(I18n.t('autonomia.contratados.pausado.nota_cotacao_bloqueada'))
    end
  end

  describe 'a oferta (Insurance::Config.oferta?)' do
    let(:preco_com_oferta) { Autonomia::PrecosDosAgentes.de(chave).with(oferta_ligada: true) }

    before do
      account.update!(internal_attributes: { Autonomia::Agents::Nicho::NICHO_KEY => 'seguros',
                                             Autonomia::Agents::Nicho::PERFIL_KEY => 'corretora' })
      account.enable_features!('cotacao_oferta')
      allow(Autonomia::PrecosDosAgentes).to receive(:de).and_call_original
      allow(Autonomia::PrecosDosAgentes).to receive(:de).with(chave).and_return(preco_com_oferta)
    end

    it 'aparece na conta de seguros sem a Cotação, com a flag e o interruptor ligados' do
      expect(config.oferta?(account)).to be(true)
    end

    it 'some com a marca, com o plano, com o bloqueio, sem a flag, sem o interruptor ou fora de seguros' do
      expect(config.oferta?(config.enable_for!(account))).to be(false)
      config.disable_for!(account)

      plano_da_oferta
      expect(config.oferta?(account)).to be(false)
      Autonomia::PlanoDeAgente.de(account, chave).destroy!

      config.bloquear!(account)
      expect(config.oferta?(account)).to be(false)
      config.desbloquear!(account)

      account.disable_features!('cotacao_oferta')
      expect(config.oferta?(account)).to be(false)
      account.enable_features!('cotacao_oferta')

      allow(Autonomia::PrecosDosAgentes).to receive(:de).with(chave).and_return(preco_com_oferta.with(oferta_ligada: false))
      expect(config.oferta?(account)).to be(false)
      allow(Autonomia::PrecosDosAgentes).to receive(:de).with(chave).and_return(preco_com_oferta)

      account.update!(internal_attributes: account.internal_attributes.merge(Autonomia::Agents::Nicho::NICHO_KEY => 'geral'))
      expect(config.oferta?(account)).to be(false)
    end
  end

  # Quem escreve a marca e o bloqueio da Cotação: só o super admin (os dois botões da conta e a aba "Agentes
  # cobrados"), pela `Insurance::Liberacao` e pelo `Insurance::Config`. Um escritor novo (job, rake, API da conta)
  # liberaria ou bloquearia a Cotação sem o plano saber: falha aqui até alguém revisar.
  it 'só o super admin escreve a marca e o bloqueio da Cotação' do
    # A ESCRITA das chaves da Cotação (a chave num hash, pelo nome ou pela constante) e os escritores dela. Ler a chave
    # (payload da conta, contas atuais) e gravar as chaves de outro módulo em internal_attributes não entram.
    chaves = %w[autonomia_insurance_enabled autonomia_insurance_bloqueada autonomia_insurance_bloqueios]
    escritas = ['Insurance::Config.enable_for!', 'Insurance::Config.disable_for!', 'Insurance::Config.bloquear!',
                'Insurance::Config.desbloquear!', 'Insurance::Liberacao.mudar!',
                *%w[INTERNAL_ATTR_KEY BLOQUEADA_KEY BLOQUEIOS_KEY].flat_map do |constante|
                  ["Insurance::Config::#{constante} =>", "Insurance::Config::#{constante}] ="]
                end,
                *chaves.flat_map { |chave| ["'#{chave}' =>", "\"#{chave}\" =>", "#{chave}:"] }]
    conhecidos = %w[
      app/controllers/super_admin/accounts_controller.rb
      app/controllers/super_admin/agentes_cobrados_controller.rb
      app/services/autonomia/insurance/config.rb
      app/services/autonomia/insurance/liberacao.rb
    ]
    escrevem = Dir.glob(Rails.root.join('{app,lib,enterprise}/**/*.{rb,rake,erb,jbuilder}'))
                  .select { |arquivo| escritas.any? { |escrita| File.read(arquivo).include?(escrita) } }
                  .map { |arquivo| Pathname(arquivo).relative_path_from(Rails.root).to_s }

    expect(escrevem - conhecidos).to be_empty
  end
end
