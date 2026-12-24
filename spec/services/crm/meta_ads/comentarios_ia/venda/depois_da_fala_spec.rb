require 'rails_helper'

# #4010: o que só vale quando a fala saiu inteira.
RSpec.describe Crm::MetaAds::ComentariosIa::Venda::DepoisDaFala do
  include_context 'with a venda na conversa'

  let!(:care) { create(:crm_meta_ads_comment_care, account: account, inbox: inbox, sells_text: 'Curso') }
  let(:conversation) { do_post(care) }
  let(:nascenca) { { instruction: 'Receba bem.', config: { 'venda' => Crm::MetaAds::ComentariosIa::Venda.impressao('Receba bem.') } } }

  def na_conversa!(atendente)
    vinculo = Autonomia::Agents::AgentInbox.kept.find_by!(agent: atendente, inbox: inbox)
    conversation.update!(assignee: nil, ai_assignee: vinculo.agent_bot)
    vinculo
  end

  def espera? = conversation.reload.bot_handoff_waiting?

  it 'a oferta que saiu fica marcada' do
    vinculo = na_conversa!(na_porta(agente('Ana')))
    described_class.call(conversation, vinculo, { 'ofereceu' => care.id })

    expect(Crm::MetaAdsCommentSale.sole).to have_attributes(care_id: care.id, offered_at: be_present)
  end

  it 'a atendente da venda sem nada a dizer passa a conversa uma vez, sem aviso da venda', :aggregate_failures do
    vinculo = na_conversa!(na_porta(agente('Ana', **nascenca)))

    expect { 2.times { described_class.call(conversation, vinculo, { 'parou' => true }) } }
      .to change(Autonomia::Agents::AgentEvent.handed_off, :count).by(1)
    expect(espera?).to be(true)
    expect(Notification.where(notification_type: %w[venda_no_direct direct_parado])).to be_empty
  end

  # Decisão do Rodrigo (#2154): funil sem passagem não avisa a equipe. Só a atendente que a venda criou passa por aqui.
  [true, false].each do |chave|
    it "agente que já era da conta nunca passa por aqui (chave #{chave ? 'ligada' : 'desligada'})", :aggregate_failures do
      vinculo = na_conversa!(na_porta(agente('Clara')))
      account.disable_features!(Crm::MetaAds::ComentariosIa::Venda::FLAG) unless chave
      described_class.call(conversation, vinculo, { 'parou' => true })

      expect(espera?).to be(false)
      expect(Autonomia::Agents::AgentEvent.handed_off).to be_empty
    end
  end

  it 'a que ganhou outra instrução também não' do
    atendente = na_porta(agente('Ana', **nascenca))
    vinculo = na_conversa!(atendente)
    atendente.update!(instruction: 'Atenda e agende.')
    described_class.call(conversation, vinculo, { 'parou' => true })

    expect(espera?).to be(false)
  end

  it 'voltou a vender antes de a fala acabar: não passa' do
    vinculo = na_conversa!(na_porta(agente('Ana', **nascenca)))
    care.update!(selling_since: Time.current)
    described_class.call(conversation, vinculo, { 'parou' => true })

    expect(espera?).to be(false)
  end
end
