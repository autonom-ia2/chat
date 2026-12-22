require 'rails_helper'

# #3306: a pergunta respondida no próprio comentário. O agente escreve antes de qualquer envio; o que ele não sabe fica com
# o dono, sem frase fixa, e nenhum privado sai.
RSpec.describe Crm::MetaAds::ComentariosIa::Cuidar do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let!(:care) do
    create(:crm_meta_ads_comment_care, account: account, target_id: '1790', modes: ['comment'], offer: nil, message: nil, phrases: [],
                                       price_reply: nil)
  end
  let(:rede) do
    instance_double(Crm::MetaAds::ComentariosIa::Rede::Instagram, responder: true, esconder: true, privado_disponivel?: true,
                                                                  legenda: 'Seguro viagem', ler_pai: nil,
                                                                  ler: { text: 'Cobre bagagem?', from_name: 'carla.mendes' })
  end
  let(:classificador) { instance_double(Crm::MetaAds::ComentariosIa::Classificador) }
  let(:escrita) { instance_double(Crm::MetaAds::ComentariosIa::Escrita) }

  def comentario(from_id: 'igsid-1')
    Crm::MetaAds::ComentariosIa::Comentario.new(
      network: 'instagram', account_id: account.id, inbox_id: inbox.id, owner_id: 'ig-1', post_id: '1790', ad_id: nil,
      comment_id: 'c-1', parent_id: nil, from_id: from_id, created_time: 1.minute.ago
    )
  end

  def cuidar(**mudancas)
    described_class.new(comentario(**mudancas), rede: rede, classificador: classificador).call
  end

  def decide(decisao)
    avaliacao = Crm::MetaAds::ComentariosIa::Classificador::Avaliacao.new(chave: decisao, escolha: decisao, certeza: 0.9)
    allow(classificador).to receive(:avaliar!).and_return(avaliacao)
  end

  def acoes
    Crm::MetaAdsCommentAction.where(account_id: account.id, comment_id: 'c-1').pluck(:action).sort
  end

  before do
    account.enable_features!(described_class::FLAG)
    allow(rede).to receive(:privado)
    allow(Crm::MetaAds::ComentariosIa::Escrita).to receive(:new).and_return(escrita)
    decide('public')
  end

  it 'responde no comentário com o que o agente escreveu, sem privado, e soma a resposta no cuidado', :aggregate_failures do
    allow(escrita).to receive(:textos).with('public', comentario: 'Cobre bagagem?', pai: nil).and_return(publico: 'Cobre sim!', material: [])

    expect { cuidar }.to change { care.reload.public_answers_count }.from(0).to(1)

    expect(rede).to have_received(:responder).once.with('Cobre sim!')
    expect(rede).not_to have_received(:privado)
    expect(acoes).to eq(%w[ai_seen])
    expect(Crm::MetaAdsCommentAction.sole.ai_decision).to eq('public')
  end

  it 'o mesmo comentário entregue de novo não é respondido duas vezes' do
    allow(escrita).to receive(:textos).and_return(publico: 'Cobre sim!')

    2.times { cuidar }

    expect(rede).to have_received(:responder).once
  end

  it 'o agente não sabe: fica com o dono, e nada é publicado', :aggregate_failures do
    allow(escrita).to receive(:textos).and_return(dono: 'no_knowledge')

    expect { cuidar }.not_to(change { care.reload.public_answers_count })

    expect(rede).not_to have_received(:responder)
    expect(acoes).to eq(%w[ai_seen kept_for_owner])
  end

  it 'pediu o material, que o comentário não entrega: fica com o dono, sem resposta e sem conversa urgente (#4039)', :aggregate_failures do
    allow(escrita).to receive(:textos)
    decide('material_request')

    expect { cuidar }.not_to change(Conversation, :count)

    expect(escrita).not_to have_received(:textos)
    expect(rede).not_to have_received(:responder)
    expect(rede).not_to have_received(:privado)
    expect(acoes).to eq(%w[ai_seen kept_for_owner])
    expect(Crm::MetaAdsCommentAction.find_by(action: 'ai_seen').ai_decision).to eq('material_request')
  end

  it 'sem saber quem comentou, não responde: pode ser a própria conta', :aggregate_failures do
    allow(escrita).to receive(:textos)

    cuidar(from_id: nil)

    expect(escrita).not_to have_received(:textos)
    expect(rede).not_to have_received(:responder)
    expect(acoes).to eq(%w[ai_seen ai_unread])
  end

  it 'o dono pausou ou desligou a resposta enquanto a IA escrevia: nada sai, e fica com ele', :aggregate_failures do
    [{ status: 'paused' }, { status: 'on', modes: ['private'], message: 'Oi!', phrases: ['Te chamei'], para_quem: 'Quem pedir' }].each do |mudanca|
      Crm::MetaAdsCommentAction.where(account_id: account.id).delete_all
      allow(escrita).to receive(:textos) do
        Crm::MetaAdsCommentCare.find(care.id).update!(mudanca)
        { publico: 'Cobre sim!' }
      end

      cuidar

      expect(acoes).to eq(%w[ai_seen ai_unread])
      care.reload.update!(status: 'on', modes: ['comment'])
    end
    expect(rede).not_to have_received(:responder)
  end

  it 'alguém da equipe respondeu enquanto a IA escrevia: ela não responde por cima', :aggregate_failures do
    allow(escrita).to receive(:textos) do
      Crm::MetaAdsCommentAction.record!(account: account, network: 'instagram', comment_id: 'c-1', action: 'reply', actor: 'user',
                                        user: create(:user, account: account))
      { publico: 'Cobre sim!' }
    end

    cuidar

    expect(rede).not_to have_received(:responder)
    expect(acoes).to eq(%w[ai_seen reply])
  end

  it 'a Meta recusou a resposta: "não cuidei", e não conta como respondida', :aggregate_failures do
    allow(escrita).to receive(:textos).and_return(publico: 'Cobre sim!')
    allow(rede).to receive(:responder).and_return(false)

    expect { cuidar }.not_to(change { care.reload.public_answers_count })

    expect(acoes).to eq(%w[ai_seen ai_unread])
  end

  it 'a IA fora do ar ao escrever: solta a leitura, e o job tenta de novo', :aggregate_failures do
    allow(escrita).to receive(:textos).and_raise(Crm::MetaAds::ComentariosIa::Classificador::Indisponivel.new('writing_unavailable'))

    expect { cuidar }.to raise_error(Crm::MetaAds::ComentariosIa::Classificador::Indisponivel)

    expect(acoes).to eq([])
    expect(rede).not_to have_received(:responder)
  end

  it 'com os dois ligados, quem é o caso do privado segue recebendo o privado' do
    care.update!(modes: %w[comment private], message: 'Oi!', phrases: ['Te chamei no privado'], para_quem: 'Quem pedir o guia')
    allow(rede).to receive(:ler).and_return({ text: 'Quero o guia', from_name: 'carla.mendes', from_id: 'igsid-1' })
    allow(escrita).to receive(:textos).with('private', comentario: 'Quero o guia', pai: nil).and_return(privado: 'O guia', publico: 'Te mandei!')
    allow(rede).to receive(:privado).and_return(Crm::MetaAds::ComentariosIa::Rede::Envio.new(ok: true, conversation: nil))
    decide('private')

    expect { cuidar }.not_to(change { care.reload.public_answers_count })

    expect(rede).to have_received(:privado).with(care, texto: 'O guia')
    expect(rede).to have_received(:responder).with('Te mandei!')
  end
end
