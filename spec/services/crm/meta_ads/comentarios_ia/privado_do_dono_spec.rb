require 'rails_helper'

# #3489: a régua do botão "Mandar o privado do agente".
RSpec.describe Crm::MetaAds::ComentariosIa::PrivadoDoDono do
  let(:account) { create(:account) }
  let(:fonte) { instance_double(Crm::MetaAds::ComentariosIa::Fonte, redes: { 'facebook' => { inbox_id: nil, post_id: '1' } }) }
  let(:cuidado) { create(:crm_meta_ads_comment_care, account: account, target_kind: 'post', target_id: '1790', status: 'on') }
  let(:regua) { described_class.new(account: account, cuidado: cuidado, fonte: fonte) }

  def linha(id = '1', network: 'instagram', momento: 1.day.ago)
    { id: id, network: network, momento: momento }
  end

  %w[unread skipped no_private kept not_caught waiting failed].each do |motivo|
    it "cabe quando o motivo é #{motivo}" do
      expect(regua.recusa(linha, motivo)).to be_nil
      expect(regua.pode?(linha, motivo)).to be(true)
    end
  end

  it 'a reclamação vai para a equipe, com urgência: o botão não cabe' do
    expect(regua.recusa(linha, 'complaint')).to eq('not_waiting')
  end

  it 'o privado que já saiu, ou pode ter saído, não cabe: confira no direct antes' do
    expect(regua.recusa(linha, 'already_sent')).to eq('already_sent')
    expect(regua.recusa(linha, 'unsure')).to eq('already_sent')
  end

  it 'mais de 7 dias, e comentário sem hora, não cabem: a Meta não aceita mais' do
    expect(regua.recusa(linha(momento: 8.days.ago), 'unread')).to eq('too_old')
    expect(regua.recusa(linha(momento: nil), 'unread')).to eq('too_old')
  end

  it 'cuidado pausado, desligado ou sem o modo privado não cabe' do
    cuidado.update!(status: 'paused')
    expect(regua.recusa(linha, 'unread')).to eq('not_on')
    expect(described_class.new(account: account, cuidado: nil, fonte: fonte).recusa(linha, 'unread')).to eq('not_on')

    cuidado.update!(status: 'on', modes: ['comment'])
    expect(regua.recusa(linha, 'unread')).to eq('no_private_mode')
  end

  it 'a rede que não libera o privado não cabe' do
    allow(Crm::MetaAds::ComentariosIa::Rede).to receive(:privado_na_fonte?).and_return(false)

    expect(regua.recusa(linha, 'unread')).to eq('private_unavailable')
  end

  describe 'o que já aconteceu no comentário (lido do banco)' do
    def gravar(acao, id: '9', actor: 'ai', quando: Time.current, **extras)
      Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: id, action: acao, actor: actor, **extras)
                               .tap { |gravada| gravada.update_columns(at: quando) } # rubocop:disable Rails/SkipsModelValidations
    end

    it 'o privado deste comentário já reservado ou mandado (toque duplo, outro dono, o motor, o Facebook): já saiu' do
      expect(regua.recusa(linha('9'), 'skipped')).to be_nil

      gravar('private_reply')

      expect(described_class.new(account: account, cuidado: cuidado, fonte: fonte).recusa(linha('9'), 'skipped')).to eq('already_sent')
    end

    it 'a reserva que ficou para trás (o worker caiu antes de chamar a Meta) não trava o dono' do
      gravar('private_reply', quando: 5.minutes.ago)

      expect(regua.recusa(linha('9'), 'skipped')).to be_nil
    end

    it 'a equipe já respondeu, escondeu ou apagou, ou a IA já respondeu no comentário: não precisa mais do privado' do
      gravar('reply', actor: 'user')
      gravar('reply', id: '10')

      expect(regua.recusa(linha('9'), 'skipped')).to eq('not_waiting')
      expect(regua.recusa(linha('10'), 'skipped')).to eq('not_waiting')
    end

    it 'a IA que escondeu o comentário e a equipe mostrou de novo: o dono ainda pode chamar a pessoa' do
      gravar('ai_seen', quando: 1.hour.ago)
      gravar('hide')
      gravar('show', actor: 'user')

      expect(regua.recusa(linha('9'), 'skipped')).to eq('not_waiting')
    end

    it 'a IA leu há pouco e não gravou desfecho: ela ainda decide, e o dono espera' do
      gravar('ai_seen', quando: 2.minutes.ago)

      expect(regua.recusa(linha('9'), 'skipped')).to eq('ai_working')
    end

    it 'a IA leu há mais que a espera dela e não agiu: o comentário é do dono' do
      gravar('ai_seen', quando: 11.minutes.ago)

      expect(regua.recusa(linha('9'), 'skipped')).to be_nil
    end

    it 'a marca do pedido do dono não conta como desfecho da IA' do
      gravar('ai_seen', quando: 2.minutes.ago)
      gravar('owner_private_tried')

      expect(regua.recusa(linha('9'), 'skipped')).to eq('ai_working')
    end

    it 'o assunto da pessoa próxima (#4009) também não: a IA ainda decide o que fazer' do
      gravar('ai_seen', quando: 2.minutes.ago)
      gravar('close_person_topic')

      expect(regua.recusa(linha('9'), 'skipped')).to eq('ai_working')
    end

    it 'o recado pessoal de quem é próximo (#4009) não recebe o material; o pedido da empresa que ficou com o dono, sim', :aggregate_failures do
      { '9' => 'pessoal', '10' => 'empresa' }.each do |id, assunto|
        gravar('ai_seen', id: id, quando: 1.hour.ago)
        gravar('close_person_topic', id: id, ai_decision: assunto, ai_confidence: 0.95)
        gravar('kept_for_owner', id: id)
      end

      expect(regua.motivo_gravado(linha('9'))).to eq('close_person')
      expect(regua.recusa(linha('9'), 'close_person')).to eq('not_waiting')
      expect(regua.motivo_gravado(linha('10'))).to eq('no_private')
      expect(regua.recusa(linha('10'), 'no_private')).to be_nil
    end

    it 'diz o motivo gravado e a hora do último pedido do dono' do
      gravar('ai_seen', quando: 1.hour.ago)
      gravar('ai_unread', quando: 1.hour.ago)
      depois = gravar('owner_private_tried', quando: 1.minute.ago)

      expect(regua.motivo_gravado(linha('9'))).to eq('unread')
      expect(regua.tentou_em(linha('9'))).to be_within(1.second).of(depois.at)
      expect(regua.motivo_gravado(linha('8'))).to eq('waiting')
      expect(regua.tentou_em(linha('8'))).to be_nil
    end

    it 'carrega as ações de vários comentários de uma vez' do
      gravar('ai_seen', id: '1', quando: 1.hour.ago)
      gravar('ai_seen', id: '2', quando: 1.hour.ago)
      allow(Crm::MetaAdsCommentAction).to receive(:where).and_call_original

      regua.carregar(%w[1 2])
      regua.recusa(linha('1'), 'skipped')
      regua.recusa(linha('2'), 'skipped')

      expect(Crm::MetaAdsCommentAction).to have_received(:where).once
    end
  end
end
