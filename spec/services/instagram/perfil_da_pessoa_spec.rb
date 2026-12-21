require 'rails_helper'

# #4009: o perfil de quem já tem contato na caixa, como quem veio de comentário.
RSpec.describe Instagram::PerfilDaPessoa do
  let(:account) { create(:account) }
  let(:channel) { create(:channel_instagram, account: account, instagram_id: '17841400000000001') }
  let(:inbox) { channel.inbox }
  let(:contact) do
    create(:contact, account: account, name: 'ana.silva', additional_attributes: { 'social_profiles' => { 'instagram' => 'ana.silva' } })
  end
  let(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: inbox, source_id: 'igsid-1') }
  let(:perfil) do
    { name: 'Ana Silva', username: 'ana.silva', profile_pic: 'https://chatwoot-assets.local/ana.png', id: 'igsid-1', follower_count: 100,
      is_user_follow_business: true, is_business_follow_user: false, is_verified_user: false }
  end

  after { Redis::Alfred.delete("instagram:perfil:#{contact_inbox.id}") }

  def meta_responde(corpo, status: 200)
    stub_request(:get, 'https://graph.instagram.com/v22.0/igsid-1')
      .with(query: hash_including('fields' => described_class::CAMPOS.join(',')))
      .to_return(status: status, body: corpo.to_json, headers: { 'Content-Type' => 'application/json' })
  end

  def meta_recusa(codigo, status: 400)
    meta_responde({ error: { message: 'recusado', code: codigo } }, status: status)
  end

  def ler
    described_class.new(contact_inbox).reler!
  end

  describe '#reler!' do
    it 'grava os campos da Meta e a hora da leitura em quem veio de comentário', :aggregate_failures do
      meta_responde(perfil)

      freeze_time do
        expect { ler }.to have_enqueued_job(Instagram::FotoDaPessoaJob).with(contact, 'https://chatwoot-assets.local/ana.png')
        expect(contact.reload.name).to eq('Ana Silva')
        expect(contact.additional_attributes).to include(
          'social_instagram_user_name' => 'ana.silva', 'social_instagram_follower_count' => 100,
          'social_instagram_is_user_follow_business' => true, 'social_instagram_is_business_follow_user' => false,
          'social_instagram_is_verified_user' => false, 'instagram_profile_read' => { 'inbox_id' => inbox.id, 'at' => Time.current.to_i }
        )
      end
    end

    it 'não troca o nome, a foto nem as outras redes que a equipe pôs', :aggregate_failures do
      contact.update!(name: 'Ana da padaria', additional_attributes: { 'social_profiles' => { 'instagram' => 'ana.silva', 'linkedin' => 'ana' } })
      contact.avatar.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
      meta_responde(perfil)

      expect { ler }.not_to have_enqueued_job(Instagram::FotoDaPessoaJob)
      expect(contact.reload.name).to eq('Ana da padaria')
      expect(contact.additional_attributes['social_profiles']).to eq('instagram' => 'ana.silva', 'linkedin' => 'ana')
    end

    it 'o @ que a equipe digitou nas redes do contato fica' do
      contact.update!(additional_attributes: { 'social_profiles' => { 'instagram' => 'padaria.da.ana' },
                                               'social_instagram_user_name' => 'ana.silva' })
      meta_responde(perfil)

      ler

      expect(contact.reload.additional_attributes['social_profiles']).to eq('instagram' => 'padaria.da.ana')
    end

    it 'quem trocou de @ depois do comentário também ganha o nome' do
      contact.update!(name: 'ana.antiga', additional_attributes: { 'social_profiles' => { 'instagram' => 'ana.antiga' } })
      meta_responde(perfil)

      ler

      expect(contact.reload.name).to eq('Ana Silva')
      expect(contact.additional_attributes['social_profiles']).to eq('instagram' => 'ana.silva')
    end

    it 'o nome da equipe fica, mesmo com o @ antigo nas redes' do
      contact.update!(name: 'Padaria da Ana', additional_attributes: { 'social_profiles' => { 'instagram' => 'padaria.da.ana' } })
      meta_responde(perfil)

      ler

      expect(contact.reload).to have_attributes(name: 'Padaria da Ana')
      expect(contact.additional_attributes['social_profiles']).to eq('instagram' => 'padaria.da.ana')
    end

    it 'depois da primeira leitura, o nome fica mesmo igual ao @' do
      contact.update!(additional_attributes: { 'social_profiles' => { 'instagram' => 'padaria.da.ana' }, 'social_instagram_user_name' => 'ana.silva',
                                               'instagram_profile_read' => { 'inbox_id' => inbox.id, 'at' => 2.days.ago.to_i } })
      meta_responde(perfil)

      ler

      expect(contact.reload.name).to eq('ana.silva')
    end

    it 'o campo que a Meta deixou de dizer volta a ser "não se sabe"' do
      contact.update!(additional_attributes: { 'social_instagram_is_business_follow_user' => true })
      meta_responde(perfil.except(:is_business_follow_user))

      ler

      expect(contact.reload.additional_attributes).not_to have_key('social_instagram_is_business_follow_user')
    end

    it 'sem novidade, só renova a hora, sem avisar que o contato mudou', :aggregate_failures do
      meta_responde(perfil)
      ler
      travel_to(2.days.from_now) do
        allow(Rails.configuration.dispatcher).to receive(:dispatch)
        described_class.new(ContactInbox.find(contact_inbox.id)).reler!

        expect(Rails.configuration.dispatcher).not_to have_received(:dispatch)
        expect(contact.reload.additional_attributes.dig('instagram_profile_read', 'at')).to eq(Time.current.to_i)
      end
    end

    it 'sem consentimento ainda (230), não muda nada e não é erro', :aggregate_failures do
      meta_recusa(230)

      expect { ler }.not_to(change { contact.reload.attributes })
      expect(channel.reauthorization_required?).to be(false)
    end

    it 'pessoa que a Meta não acha (100) não vira contato desconhecido' do
      meta_recusa(100)

      expect { ler }.not_to(change { contact.reload.attributes })
    end

    it 'com o login vencido (190), pede para reconectar a caixa' do
      meta_recusa(190)

      ler

      expect(channel.reauthorization_required?).to be(true)
    end

    it 'com a caixa já esperando reconexão, não vai à Meta' do
      leitura = meta_responde(perfil)
      channel.prompt_reauthorization!

      ler

      expect(leitura).not_to have_been_requested
    end

    it 'com a Meta fora do ar, sobe para o job tentar de novo' do
      meta_recusa(2, status: 500)

      expect { ler }.to raise_error(Instagram::CommentsClient::Unavailable)
    end
  end

  describe '.reler_se_preciso' do
    def lida(quando, caixa: inbox)
      contact.update!(additional_attributes: { 'instagram_profile_read' => { 'inbox_id' => caixa.id, 'at' => quando.to_i } })
    end

    it 'várias mensagens seguidas pedem uma leitura só' do
      expect { 3.times { described_class.reler_se_preciso(contact_inbox) } }
        .to have_enqueued_job(Instagram::PerfilDaPessoaJob).with(contact_inbox.id).exactly(:once)
    end

    it 'lida há pouco, não relê' do
      lida(23.hours.ago)

      expect { described_class.reler_se_preciso(contact_inbox) }.not_to have_enqueued_job(Instagram::PerfilDaPessoaJob)
    end

    it 'lida há mais de um dia, relê' do
      lida(25.hours.ago)

      expect { described_class.reler_se_preciso(contact_inbox) }.to have_enqueued_job(Instagram::PerfilDaPessoaJob)
    end

    it 'lida pelo perfil de outra caixa, relê' do
      lida(1.minute.ago, caixa: create(:inbox, account: account))

      expect { described_class.reler_se_preciso(contact_inbox) }.to have_enqueued_job(Instagram::PerfilDaPessoaJob)
    end

    it 'depois de lida, a trava sai: a volta de outra caixa relê na hora' do
      described_class.reler_se_preciso(contact_inbox)
      meta_responde(perfil)
      described_class.new(contact_inbox).reler!
      lida(1.minute.ago, caixa: create(:inbox, account: account))

      expect { described_class.reler_se_preciso(ContactInbox.find(contact_inbox.id)) }.to have_enqueued_job(Instagram::PerfilDaPessoaJob)
    end

    it 'com o contato já apagado, não faz nada' do
      contact_inbox.contact.delete

      expect { described_class.reler_se_preciso(ContactInbox.find(contact_inbox.id)) }.not_to have_enqueued_job(Instagram::PerfilDaPessoaJob)
    end

    it 'fora do canal do Instagram, não faz nada' do
      outro = create(:contact_inbox, contact: contact)

      expect { described_class.reler_se_preciso(outro) }.not_to have_enqueued_job(Instagram::PerfilDaPessoaJob)
    end
  end

  describe '.para_a_mescla' do
    let(:absorvido) { { 'city' => 'Santos', 'social_instagram_is_user_follow_business' => true, 'instagram_profile_read' => { 'inbox_id' => 2 } } }

    it 'quem fica com a própria leitura não recebe os campos da outra' do
      fica = { 'instagram_profile_read' => { 'inbox_id' => 1 } }

      expect(described_class.para_a_mescla(absorvido, fica)).to eq('city' => 'Santos')
    end

    it 'quem nunca foi lido recebe a ficha inteira do absorvido' do
      expect(described_class.para_a_mescla(absorvido, { 'city' => 'Recife' })).to eq(absorvido)
    end
  end
end
