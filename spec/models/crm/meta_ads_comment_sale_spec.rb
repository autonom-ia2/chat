require 'rails_helper'

RSpec.describe Crm::MetaAdsCommentSale do
  let(:account) { create(:account) }
  let(:sale) { create(:crm_meta_ads_comment_sale, account: account, phone: '+5511987654321', best_time: 'à tarde') }

  it 'guarda uma venda por conversa em cada cuidado' do
    outro_cuidado = create(:crm_meta_ads_comment_care, account: account)

    expect(build(:crm_meta_ads_comment_sale, account: account, care: sale.care, conversation: sale.conversation)).not_to be_valid
    expect(build(:crm_meta_ads_comment_sale, account: account, care: outro_cuidado, conversation: sale.conversation)).to be_valid
  end

  it 'o banco recusa a segunda venda da mesma conversa, com dois jobs ao mesmo tempo' do
    repetida = build(:crm_meta_ads_comment_sale, account: account, care: sale.care, conversation: sale.conversation)

    expect { repetida.save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it 'recusa o cuidado e a conversa de outra conta', :aggregate_failures do
    expect(build(:crm_meta_ads_comment_sale, account: account, care: create(:crm_meta_ads_comment_care))).not_to be_valid
    expect(build(:crm_meta_ads_comment_sale, account: account, conversation: create(:conversation))).not_to be_valid
  end

  it 'só aponta para mensagem da própria conversa', :aggregate_failures do
    dela = create(:message, account: account, inbox: sale.conversation.inbox, conversation: sale.conversation)
    da_mesma_conta = create(:message, account: account, conversation: create(:conversation, account: account))
    de_outra_conta = create(:message, account: account, inbox: sale.conversation.inbox, conversation: sale.conversation)
    de_outra_conta.update_columns(account_id: create(:account).id) # rubocop:disable Rails/SkipsModelValidations

    %i[wants_message price_message].each do |qual|
      expect(sale.tap { |venda| venda.assign_attributes(qual => dela) }).to be_valid
      [da_mesma_conta, de_outra_conta].each { |alheia| expect(sale.tap { |venda| venda.assign_attributes(qual => alheia) }).not_to be_valid }
      sale.reload
    end
  end

  it 'a mensagem apagada sozinha não trava a venda' do
    sale.update_columns(wants_message_id: 0) # rubocop:disable Rails/SkipsModelValidations

    expect(sale.reload).to be_valid
  end

  it 'guarda o WhatsApp em E.164, sem o que vier em volta, e o vazio como nulo', :aggregate_failures do
    ['+55 11 98765-4322', ' +5511987654322 à tarde'].each do |numero|
      sale.update!(phone: numero)
      expect(sale.reload.phone).to eq('+5511987654322')
    end
    ['11987654321', '+551198', 'me chama lá'].each do |numero|
      expect(build(:crm_meta_ads_comment_sale, account: account, phone: numero)).not_to be_valid
    end
    sale.update!(phone: ' ')
    expect(sale.reload.phone).to be_nil
  end

  # O WhatsApp que a pessoa deixou é dado pessoal: não sobra em nenhum caminho que a apaga.
  describe 'o número da pessoa sai junto' do
    before { sale }

    it 'com a conversa' do
      sale.conversation.destroy!

      expect(described_class.exists?(sale.id)).to be(false)
    end

    it 'com a conversa apagada direto no banco, sem callback' do
      Conversation.where(id: sale.conversation_id).delete_all

      expect(described_class.exists?(sale.id)).to be(false)
    end

    it 'com o contato, no job que apaga as conversas dele' do
      perform_enqueued_jobs(only: ActiveRecord::DestroyAssociationAsyncJob) { sale.conversation.contact.destroy! }

      expect(described_class.exists?(sale.id)).to be(false)
    end

    it 'com o contato, também quando a conta guarda os cards sem dado pessoal' do
      account.enable_features!(Crm::Cards::Anonimizador::FLAG)

      perform_enqueued_jobs(only: ActiveRecord::DestroyAssociationAsyncJob) { sale.conversation.contact.destroy! }

      expect(described_class.exists?(sale.id)).to be(false)
    end

    it 'com o cuidado do post' do
      sale.care.destroy!

      expect(described_class.exists?(sale.id)).to be(false)
    end

    it 'com a conta, sem tocar as outras' do
      de_fora = create(:crm_meta_ads_comment_sale, phone: '+5511987654322')

      Autonomia::ExclusaoDaConta.new(account).perform

      expect(described_class.where(id: [sale.id, de_fora.id]).pluck(:id)).to eq([de_fora.id])
    end
  end

  it 'na mescla de contatos, a venda segue com a conversa' do
    fica = create(:contact, account: account)

    ContactMergeAction.new(account: account, base_contact: fica, mergee_contact: sale.conversation.contact).perform

    expect(sale.reload.conversation.contact).to eq(fica)
  end
end
