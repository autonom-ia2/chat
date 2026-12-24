require 'rails_helper'

# #2084/#2085: "Este contato é" — interessado (o padrão), parceiro do mercado ou não é negócio. Uma regra só, atrás da
# flag contato_relacao; desligada, todo contato é do funil.
RSpec.describe Crm::Relacao do
  let(:account) { create(:account) }
  let(:ana) { create(:user, account: account, role: :agent) }
  let(:pipeline_and_stage) { create_crm_pipeline(account: account, user: ana) }
  let(:interessado) { create(:contact, account: account) }
  let(:parceiro) { create(:contact, account: account, relacao: :parceiro) }
  let(:lixo) { create(:contact, account: account, relacao: :nao_e_negocio) }

  def card(contact)
    pipeline, stage = pipeline_and_stage
    account.crm_cards.create!(pipeline: pipeline, stage: stage, owner: ana, contact: contact,
                              title: "Card #{SecureRandom.hex(3)}")
  end

  it 'todo contato nasce interessado' do
    expect(create(:contact, account: account)).to be_relacao_interessado
  end

  context 'with contato_relacao off' do
    it 'ninguém fica fora do funil e todos os cards contam' do
      cards = [card(interessado), card(parceiro), card(lixo)]

      expect([interessado, parceiro, lixo].map { |c| described_class.fora_do_funil?(c) }).to all(be(false))
      expect(described_class.cards_do_funil(account)).to match_array(cards)
    end
  end

  context 'with contato_relacao on' do
    before { account.enable_features!('contato_relacao') }

    it 'parceiro e não é negócio ficam fora do funil; interessado e contato nenhum, não' do
      expect(described_class.fora_do_funil?(parceiro)).to be(true)
      expect(described_class.fora_do_funil?(lixo)).to be(true)
      expect(described_class.fora_do_funil?(interessado)).to be(false)
      expect(described_class.fora_do_funil?(nil)).to be(false)
    end

    it 'os Números contam o card de interessado e o card sem contato, e não os de quem está fora do funil' do
      do_interessado = card(interessado)
      sem_contato = card(nil)
      card(parceiro)
      card(lixo)

      expect(described_class.cards_do_funil(account)).to contain_exactly(do_interessado, sem_contato)
    end

    # #4009: a venda ao amigo é venda; o que não existe é o card que nasce sozinho.
    it 'pessoa próxima não vira card sozinha, mas o card criado à mão para ela conta nos Números' do
      account.enable_features!('agente_sabe_quem_fala')
      proxima = create(:contact, account: account, relacao: :proxima)
      a_mao = card(proxima)

      expect(described_class.fora_do_funil?(proxima)).to be(true)
      expect(described_class.cards_do_funil(account)).to contain_exactly(a_mao)
    end

    it 'com a flag dela desligada, quem foi marcado próxima volta a valer como interessado, sem perder a marca', :aggregate_failures do
      proxima = create(:contact, account: account, relacao: :proxima)

      expect(described_class.que_vale(proxima)).to eq('interessado')
      expect(described_class.fora_do_funil?(proxima)).to be(false)
      expect(proxima.reload).to be_relacao_proxima
    end

    it 'duas pessoas marcam a partir da mesma tela: vale a última, com a relação e o nome dela', :aggregate_failures do
      account.enable_features!('agente_sabe_quem_fala')
      ana, bruno = create_list(:user, 2, account: account, role: :administrator)
      contato = create(:contact, account: account)
      tela_da_ana, tela_do_bruno = Array.new(2) { Contact.find(contato.id) }

      [[tela_da_ana, ana, 'proxima'], [tela_do_bruno, bruno, 'interessado']].each do |tela, quem, relacao|
        Crm::Relacao::Marcar.new(contact: tela, user: quem, account_user: quem.account_users.find_by(account: account), relacao: relacao).perform
      end

      expect(contato.reload).to have_attributes(relacao: 'interessado', relacao_marcada_por_id: bruno.id)
    end

    it 'só aceita pessoa próxima com a flag dela, que depende da contato_relacao', :aggregate_failures do
      expect(described_class.aceita?(account, 'proxima')).to be(false)
      expect(described_class.aceita?(account, 'parceiro')).to be(true)

      account.enable_features!('agente_sabe_quem_fala')
      expect(described_class.aceita?(account, 'proxima')).to be(true)

      account.disable_features!('contato_relacao')
      expect(described_class.proxima_ligada?(account)).to be(false)
    end

    # O Crm::Card já recusa contato de outra conta; a conta no NOT EXISTS segura dado antigo que escapou disso.
    it 'não mistura contas: só o contato desta conta tira card dos Números desta' do
      outra = create(:account)
      outra.enable_features!('contato_relacao')
      parceiro_da_outra = create(:contact, account: outra, relacao: :parceiro)
      do_interessado = card(interessado)
      com_contato_de_fora = card(interessado)
      com_contato_de_fora.update_columns(contact_id: parceiro_da_outra.id) # rubocop:disable Rails/SkipsModelValidations

      expect(described_class.cards_do_funil(account)).to contain_exactly(do_interessado, com_contato_de_fora)
      expect(described_class.cards_do_funil(outra)).to be_empty
    end
  end

  # #4010: a dona que responde ao aviso não vira cliente no funil.
  context 'with um aviso nosso nas últimas 24 horas' do
    let(:conversa_da_dona) { conversa_pelo_celular(account, '5511987654321') }
    let(:dona) { conversa_da_dona.contact }

    before { conversa_da_dona && Crm::AvisoNoWhatsapp::Marca.gravar(account.id, '+551187654321', 'caso' => 'direct_stopped', 'inbox_id' => 1) }

    it 'não vira card sozinha, também com as flags desligadas; os outros seguem no funil', :aggregate_failures do
      expect(described_class.fora_do_funil?(dona, conversation: conversa_da_dona)).to be(true)
      do_interessado = conversa_no_oficial(account, '5511911112222', contact: interessado)
      expect(described_class.fora_do_funil?(interessado, conversation: do_interessado)).to be(false)
    end

    it 'a IA também não a acompanha como cliente', :aggregate_failures do
      expect(Crm::Ai::Config.contact_followup_disabled?(dona, conversation: conversa_da_dona)).to be(true)
      expect(Crm::Ai::Config.contact_followup_disabled?(dona)).to be(false)
    end

    it 'o cliente de número oculto que disse o telefone dela segue no funil' do
      interessado.update!(phone_number: '+5511987654321')

      expect(described_class.fora_do_funil?(interessado, conversation: conversa_pelo_celular(account, nil, contact: interessado))).to be(false)
    end

    it 'o card que ela já tinha continua nos Números' do
      dela = card(dona)

      expect(described_class.cards_do_funil(account)).to contain_exactly(dela)
    end

    it 'com o Redis fora do ar, ela segue no funil' do
      allow(Redis::Alfred).to receive(:with).and_raise(Redis::CannotConnectError)

      expect(described_class.fora_do_funil?(dona, conversation: conversa_da_dona)).to be(false)
    end
  end
end
