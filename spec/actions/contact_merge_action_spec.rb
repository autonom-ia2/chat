require 'rails_helper'

describe ContactMergeAction do
  subject(:contact_merge) { described_class.new(account: account, base_contact: base_contact, mergee_contact: mergee_contact).perform }

  let!(:account) { create(:account) }
  let!(:base_contact) do
    create(:contact, identifier: 'base_contact', email: 'old@old.com', phone_number: '', custom_attributes: { val_test: 'old', val_empty_old: '' },
                     account: account)
  end
  let!(:mergee_contact) do
    create(:contact, identifier: '', email: 'new@new.com', phone_number: '+12212345',
                     custom_attributes: { val_test: 'new', val_new: 'new', val_empty_new: '' }, account: account)
  end

  before do
    2.times.each do
      create(:conversation, contact: base_contact)
      create(:conversation, contact: mergee_contact)
      create(:message, sender: mergee_contact)
      create(:note, contact: mergee_contact, account: mergee_contact.account)
    end
  end

  describe '#perform' do
    it 'deletes mergee_contact' do
      contact_merge
      expect { mergee_contact.reload }.to raise_error(ActiveRecord::RecordNotFound)
    end

    it 'copies information from mergee contact to base contact' do
      contact_merge
      base_contact.reload
      expect(base_contact.identifier).to eq('base_contact')
      expect(base_contact.email).to eq('old@old.com')
      expect(base_contact.phone_number).to eq('+12212345')
      expect(base_contact.custom_attributes['val_test']).to eq('old')
      expect(base_contact.custom_attributes['val_new']).to eq('new')
      expect(base_contact.custom_attributes['val_empty_old']).to eq('')
      expect(base_contact.custom_attributes['val_empty_new']).to eq('')
    end

    # #4009: a ficha do Instagram é de uma leitura só, a de quem fica; o resto continua completando.
    it 'does not fill the base Instagram reading with fields from the mergee one' do
      base_contact.update!(additional_attributes: { 'instagram_profile_read' => { 'inbox_id' => 1, 'at' => 10 } })
      mergee_contact.update!(additional_attributes: { 'city' => 'Santos', 'social_instagram_is_user_follow_business' => true,
                                                      'instagram_profile_read' => { 'inbox_id' => 2, 'at' => 20 } })

      contact_merge

      # As duas têm e-mails diferentes, e quem fica guarda quando ele trocou (#4147).
      lida = base_contact.reload.additional_attributes.except(Carteira::NumeroDaConversa::EMAIL_TROCOU_EM)
      expect(lida).to eq('city' => 'Santos', 'instagram_profile_read' => { 'inbox_id' => 1, 'at' => 10 })
    end

    # #3071: a ficha nova promete que as etiquetas do absorvido passam para o que fica.
    context 'when mergee contact has labels' do
      it 'keeps the base labels and adds the mergee ones, without repeating' do
        base_contact.update!(label_list: %w[feira site])
        mergee_contact.update!(label_list: %w[site indicacao])
        contact_merge
        expect(base_contact.reload.label_list).to match_array(%w[feira site indicacao])
      end

      it 'does not repeat a label that differs only in case' do
        base_contact.update!(label_list: %w[VIP])
        mergee_contact.update!(label_list: %w[vip lead Lead])
        contact_merge
        expect(base_contact.reload.label_list.map(&:downcase)).to match_array(%w[vip lead])
      end

      it 'leaves the base labels as they were when the mergee brings nothing new' do
        base_contact.update!(label_list: %w[feira site])
        mergee_contact.update!(label_list: %w[Site])
        contact_merge
        expect(base_contact.reload.label_list).to match_array(%w[feira site])
      end
    end

    context 'when mergee contact has no labels' do
      it 'keeps the base labels' do
        base_contact.update!(label_list: %w[feira])
        contact_merge
        expect(base_contact.reload.label_list).to eq(%w[feira])
      end
    end

    context 'when base contact and merge contact are same' do
      it 'does not delete contact' do
        mergee_contact = base_contact
        contact_merge
        expect(mergee_contact.reload).not_to be_nil
      end
    end

    context 'when mergee contact has conversations' do
      it 'moves the conversations to base contact' do
        contact_merge
        expect(base_contact.conversations.count).to be 4
      end
    end

    context 'when mergee contact has contact inboxes' do
      it 'moves the contact inboxes to base contact' do
        contact_merge
        expect(base_contact.contact_inboxes.count).to be 4
      end
    end

    context 'when mergee contact has messages' do
      it 'moves the messages to base contact' do
        contact_merge
        expect(base_contact.messages.count).to be 2
      end
    end

    context 'when mergee contact has notes' do
      it 'moves the notes to base contact' do
        expect(base_contact.notes.count).to be 0
        expect(mergee_contact.notes.count).to be 2

        contact_merge

        expect(base_contact.reload.notes.count).to be 2
      end
    end

    context 'when um dos contatos já é cliente (#1144)' do
      it 'o contato que fica vira cliente com a data mais antiga' do
        base_contact.update!(contact_type: :lead)
        mergee_contact.update!(contact_type: :customer, customer_since: 2.years.ago.beginning_of_day)

        contact_merge

        base_contact.reload
        expect(base_contact).to be_customer
        expect(base_contact.customer_since).to eq(2.years.ago.beginning_of_day)
      end
    end

    context 'when um dos contatos foi marcado fora do funil (#2084)' do
      it 'o que fica, interessado, herda a marca do absorvido' do
        mergee_contact.update!(relacao: :parceiro)

        contact_merge

        expect(base_contact.reload).to be_relacao_parceiro
      end

      it 'se os dois foram marcados, vale a do que fica' do
        base_contact.update!(relacao: :nao_e_negocio)
        mergee_contact.update!(relacao: :parceiro)

        contact_merge

        expect(base_contact.reload).to be_relacao_nao_e_negocio
      end

      it 'a marca leva junto quando e quem marcou (#4009)' do
        quem = create(:user, account: account)
        quando = 2.days.ago.change(usec: 0)
        mergee_contact.update!(relacao: :proxima, relacao_marcada_em: quando, relacao_marcada_por_id: quem.id)

        contact_merge

        expect(base_contact.reload).to have_attributes(relacao: 'proxima', relacao_marcada_em: quando, relacao_marcada_por_id: quem.id)
      end

      it 'o "Interessado" que alguém respondeu passa para quem nunca foi marcado, e não é trocado pelo absorvido (#4009)' do
        quando = 2.days.ago.change(usec: 0)
        mergee_contact.update!(relacao_marcada_em: quando)

        contact_merge

        expect(base_contact.reload).to have_attributes(relacao: 'interessado', relacao_marcada_em: quando)
      end

      it 'quem fica já respondeu "Interessado": a marca do absorvido não entra por cima (#4009)' do
        base_contact.update!(relacao_marcada_em: 1.day.ago)
        mergee_contact.update!(relacao: :proxima, relacao_marcada_em: 2.days.ago)

        contact_merge

        expect(base_contact.reload).to be_relacao_interessado
      end

      it 'se só o que fica foi marcado, a marca continua' do
        base_contact.update!(relacao: :parceiro)

        contact_merge

        expect(base_contact.reload).to be_relacao_parceiro
      end
    end

    context 'when um dos contatos recusou mensagens ativas (chat#713)' do
      let(:admin) { create(:user, account: account) }

      it 'leva para o contato que fica a recusa do contato absorvido, com data, origem e autor' do
        mergee_contact.opt_out!(source: 'manual', by: admin)
        refused_at = mergee_contact.reload.opted_out_at

        contact_merge

        base_contact.reload
        expect(base_contact).to be_opted_out
        expect(base_contact.opt_out_source).to eq('manual')
        expect(base_contact.opted_out_by_id).to eq(admin.id)
        expect(base_contact.opted_out_at).to be_within(1.second).of(refused_at)
      end

      it 'mantém a recusa que o contato que fica já tinha quando a do absorvido não é mais firme' do
        base_contact.opt_out!(source: 'manual', by: admin)
        mergee_contact.opt_out!(source: 'prospecting')

        contact_merge

        base_contact.reload
        expect(base_contact.opt_out_source).to eq('manual')
        expect(base_contact.opted_out_by_id).to eq(admin.id)
      end

      it 'recusa manual do absorvido vence a da Prospecção do que fica, com a data mais antiga' do
        mergee_contact.opt_out!(source: 'manual', by: admin)
        mergee_contact.update_columns(opted_out_at: 2.days.ago) # rubocop:disable Rails/SkipsModelValidations
        base_contact.opt_out!(source: 'prospecting')

        contact_merge

        base_contact.reload
        expect(base_contact.opt_out_source).to eq('manual')
        expect(base_contact.opted_out_by_id).to eq(admin.id)
        expect(base_contact.opted_out_at).to be_within(1.second).of(mergee_contact.opted_out_at)
      end

      it 'descadastro de e-mail do absorvido vence a recusa da Prospecção do que fica' do
        mergee_contact.opt_out!(source: 'email_unsubscribe')
        base_contact.opt_out!(source: 'prospecting')

        contact_merge

        expect(base_contact.reload.opt_out_source).to eq('email_unsubscribe')
      end

      it 'pedido de parar no follow-up vence o descadastro de e-mail e a Prospecção, e perde para a manual (chat#1325)' do
        expect(described_class::OPT_OUT_PRECEDENCE).to eq(%w[manual follow_up_reply campaign_reply email_unsubscribe prospecting])
        expect(described_class::OPT_OUT_PRECEDENCE).to match_array(ContactOptOut::OPT_OUT_SOURCES)

        mergee_contact.opt_out!(source: 'follow_up_reply')
        base_contact.opt_out!(source: 'email_unsubscribe')

        contact_merge

        expect(base_contact.reload.opt_out_source).to eq('follow_up_reply')
      end

      it 'pedido de parar na resposta a campanha vence o descadastro de e-mail (#1449)' do
        mergee_contact.opt_out!(source: 'campaign_reply')
        base_contact.opt_out!(source: 'email_unsubscribe')

        contact_merge

        expect(base_contact.reload.opt_out_source).to eq('campaign_reply')
      end

      it 'recusa manual do que fica vence o pedido de parar no follow-up do absorvido, que volta quando a manual é desfeita' do
        pipeline, stage = create_crm_pipeline(account: account, user: admin)
        state = { 'opted_out' => true, 'opt_out_contact_id' => mergee_contact.id }
        card = account.crm_cards.create!(pipeline: pipeline, stage: stage, contact: mergee_contact, title: 'Pediu para parar',
                                         metadata: { 'ai' => { 'auto_followup_state' => state } })
        base_contact.opt_out!(source: 'manual', by: admin)
        mergee_contact.opt_out!(source: 'follow_up_reply')

        contact_merge
        expect(base_contact.reload.opt_out_source).to eq('manual')
        expect(card.reload.metadata['ai']['auto_followup_state']['opt_out_contact_id']).to eq(base_contact.id)

        base_contact.release_manual_opt_out!(by: admin)

        base_contact.reload
        expect(base_contact).to be_opted_out
        expect(base_contact.opt_out_source).to eq('follow_up_reply')
      end

      it 'desfazer a recusa do lead depois da mescla não tira a recusa manual que veio do absorvido' do
        base_contact.update!(phone_number: '+5531988887002')
        lead = Autonomia::Prospecting::Lead.create!(account: account, provider: 'mock', provider_place_id: 'merge-optout',
                                                    name: 'Lead mescla', phone: '+5531988887002', country: 'BR')
        Autonomia::Prospecting::ContactOptOutSync.new(account: account).refuse!(lead, user: admin)
        expect(base_contact.reload.opt_out_source).to eq('prospecting')
        mergee_contact.opt_out!(source: 'manual', by: admin)

        contact_merge
        Autonomia::Prospecting::ContactOptOutSync.new(account: account).withdraw!(lead.reload)

        base_contact.reload
        expect(base_contact).to be_opted_out
        expect(base_contact.opt_out_source).to eq('manual')
      end

      it 'leva os leads da Prospecção do absorvido para o contato que fica, e a recusa continua sustentada' do
        mergee_contact.update!(phone_number: '+5531988887051')
        base_contact.update!(phone_number: '+5531977777052')
        lead = Autonomia::Prospecting::Lead.create!(account: account, provider: 'mock', provider_place_id: 'merge-lead',
                                                    name: 'Lead absorvido', phone: '+5531988887051', country: 'BR',
                                                    contact: mergee_contact)
        Autonomia::Prospecting::ContactOptOutSync.new(account: account).refuse!(lead, user: admin)

        contact_merge

        expect(lead.reload.contact_id).to eq(base_contact.id)
        expect(Autonomia::Prospecting::ConsentVeto.new(account: account).contact_vetoed?(base_contact.reload)).to be(true)
      end

      it 'não move lead de outra conta que aponte para o id do absorvido' do
        foreign = Autonomia::Prospecting::Lead.create!(account: create(:account), provider: 'mock', provider_place_id: 'merge-foreign',
                                                       name: 'Lead de outra conta', phone: '+5531988887053', country: 'BR')
        foreign.update_columns(contact_id: mergee_contact.id) # rubocop:disable Rails/SkipsModelValidations

        contact_merge

        expect(foreign.reload.contact_id).to be_nil
      end

      it 'sem recusa dos dois lados, o contato que fica continua sem recusa' do
        contact_merge

        expect(base_contact.reload).not_to be_opted_out
      end
    end

    context 'when o contato absorvido tem vínculos do CRM' do
      let(:agent) { create_crm_agent(account: account).first }
      let(:pipeline_and_stage) { create_crm_pipeline(account: account, user: agent) }
      let(:pipeline) { pipeline_and_stage.first }
      let(:stage) { pipeline_and_stage.last }

      def create_card(contact, title)
        account.crm_cards.create!(pipeline: pipeline, stage: stage, owner: agent, contact: contact, title: title)
      end

      def create_meeting(card)
        meeting = Crm::Meeting.new(account: account, card: card, created_by: agent, title: 'Reunião', provider: 0,
                                   starts_at: 1.day.from_now, ends_at: 1.day.from_now + 1.hour, timezone: 'UTC')
        meeting.save!(validate: false)
        meeting
      end

      def create_meeting_guest(card, contact, email, meeting: create_meeting(card))
        Crm::MeetingGuest.create!(account: account, meeting: meeting, contact: contact, email: email, guest_type: :contact_guest)
      end

      it 'move os cards do absorvido para o contato que fica' do
        card = create_card(mergee_contact, 'Card do absorvido')

        contact_merge

        expect(card.reload.contact_id).to eq(base_contact.id)
      end

      it 'mantém os cards que já eram do contato que fica' do
        card = create_card(base_contact, 'Card do base')

        contact_merge

        expect(card.reload.contact_id).to eq(base_contact.id)
      end

      it 'não move card de outra conta que aponte para o id do absorvido' do
        other_account = create(:account)
        other_user = create_crm_agent(account: other_account).first
        other_pipeline, other_stage = create_crm_pipeline(account: other_account, user: other_user)
        foreign = other_account.crm_cards.create!(pipeline: other_pipeline, stage: other_stage, owner: other_user, title: 'Card de outra conta')
        foreign.update_columns(contact_id: mergee_contact.id) # rubocop:disable Rails/SkipsModelValidations

        contact_merge

        expect(foreign.reload.contact_id).to be_nil
      end

      it 'move os links por cliente do absorvido em vez de apagá-los (#1190)' do
        page = create_booking_profile(account: account, host: agent)
        invite = Crm::BookingInvite.create!(account: account, booking_profile: page, contact: mergee_contact,
                                            created_by: agent, expires_at: 7.days.from_now)
        kept = Crm::BookingInvite.create!(account: account, booking_profile: page, contact: base_contact,
                                          created_by: agent, expires_at: 7.days.from_now)

        contact_merge

        expect(invite.reload.contact_id).to eq(base_contact.id)
        expect(kept.reload.contact_id).to eq(base_contact.id)
      end

      it 'passa o "parar avisos" do absorvido para o contato que fica (#1192)' do
        stop = Crm::BookingNoticeStop.create!(account: account, contact: mergee_contact, reason: 'client_link')

        contact_merge

        expect(stop.reload.contact_id).to eq(base_contact.id)
        expect(Crm::BookingNoticeStop.where(account_id: account.id).pluck(:contact_id)).to eq([base_contact.id])
      end

      it 'mantém uma única parada quando os dois tinham parado os avisos (#1192)' do
        kept = Crm::BookingNoticeStop.create!(account: account, contact: base_contact, reason: 'client_link')
        Crm::BookingNoticeStop.create!(account: account, contact: mergee_contact, reason: 'client_link')

        expect { contact_merge }.not_to raise_error

        expect(Crm::BookingNoticeStop.where(account_id: account.id).pluck(:id, :contact_id)).to eq([[kept.id, base_contact.id]])
      end

      it 'move os follow-ups do absorvido em vez de apagá-los' do
        card = create_card(mergee_contact, 'Card com follow-up')
        follow_up = account.crm_follow_ups.create!(card: card, contact: mergee_contact, created_by: agent, title: 'Retornar',
                                                   due_at: 1.day.from_now, timezone: 'UTC')

        contact_merge

        expect(follow_up.reload.contact_id).to eq(base_contact.id)
      end

      it 'move o convidado de reunião do absorvido para o contato que fica' do
        card = create_card(mergee_contact, 'Card com reunião')
        guest = create_meeting_guest(card, mergee_contact, 'novo@new.com')

        contact_merge

        expect(guest.reload.contact_id).to eq(base_contact.id)
      end

      it 'não quebra a mescla quando os dois já são convidados da mesma reunião' do
        card = create_card(mergee_contact, 'Card com reunião')
        meeting = create_meeting(card)
        base_guest = create_meeting_guest(card, base_contact, 'old@old.com', meeting: meeting)
        mergee_guest = create_meeting_guest(card, mergee_contact, 'new@new.com', meeting: meeting)

        expect { contact_merge }.not_to raise_error

        expect(base_guest.reload.contact_id).to eq(base_contact.id)
        expect(Crm::MeetingGuest.exists?(mergee_guest.id)).to be(false)
      end
    end

    context 'when contacts belong to a different account' do
      it 'throws an exception' do
        new_account = create(:account)
        expect do
          described_class.new(account: new_account, base_contact: base_contact,
                              mergee_contact: mergee_contact).perform
        end.to raise_error('contact does not belong to the account')
      end
    end
  end
end
