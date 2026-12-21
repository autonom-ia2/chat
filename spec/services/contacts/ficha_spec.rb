require 'rails_helper'

# #4009: o contrato que as outras fases do Instagram leem. nil é "não se sabe", nunca "não".
RSpec.describe Contacts::Ficha do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }

  def contato(leitura: { 'inbox_id' => inbox.id, 'at' => 1_800_000_000 }, **)
    lidos = { 'social_instagram_is_user_follow_business' => true, 'social_instagram_is_business_follow_user' => false,
              'social_instagram_follower_count' => 321, 'social_instagram_is_verified_user' => false }
    create(:contact, account: account, additional_attributes: lidos.merge({ 'instagram_profile_read' => leitura }.compact), **)
  end

  it 'devolve o que a Meta disse e quando' do
    expect(described_class.de(contato, inbox: inbox))
      .to have_attributes(tipo: :demais, proxima?: false, cliente?: false, cliente_desde: nil, segue_a_conta: true, conta_segue: false,
                          seguidores: 321, verificado: false, lida_em: Time.zone.at(1_800_000_000))
  end

  it 'diz que é cliente, e desde quando' do
    desde = Time.zone.local(2026, 1, 2)

    expect(described_class.de(contato(contact_type: :customer, customer_since: desde), inbox: inbox))
      .to have_attributes(tipo: :cliente, cliente?: true, cliente_desde: desde)
  end

  it 'com a marca de próxima, próxima vence cliente' do
    ficha = described_class.de(contato(contact_type: :customer)).with(proxima: true)

    expect(ficha).to have_attributes(tipo: :proxima, proxima?: true, cliente?: true)
  end

  it 'lida pelo perfil de outra caixa, não diz quem segue quem' do
    outra = create(:inbox, account: account)

    expect(described_class.de(contato, inbox: outra)).to have_attributes(segue_a_conta: nil, conta_segue: nil, seguidores: 321)
  end

  it 'gravada antes de a leitura guardar a caixa, não diz quem segue quem' do
    expect(described_class.de(contato(leitura: nil), inbox: inbox))
      .to have_attributes(segue_a_conta: nil, conta_segue: nil, seguidores: 321, lida_em: nil)
  end

  it 'sem leitura nenhuma, ou sem contato, não se sabe', :aggregate_failures do
    [create(:contact, account: account), nil].each do |contact|
      expect(described_class.de(contact, inbox: inbox))
        .to have_attributes(tipo: :demais, segue_a_conta: nil, conta_segue: nil, seguidores: nil, verificado: nil, lida_em: nil)
    end
  end
end
