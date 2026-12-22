require 'rails_helper'

# #4039: o "Tentar de novo" para todos é uma segunda tentativa, e só o que chegou à Meta conta como tentativa.
RSpec.describe Crm::MetaAds::ComentariosIa::MarcaDoPedido do
  let(:account) { create(:account) }
  let(:registro) { Crm::MetaAds::ComentariosIa::Registro }
  let(:comentario) do
    Crm::MetaAds::ComentariosIa::Comentario.new(network: 'instagram', account_id: account.id, comment_id: 'c-1', ad_id: '120')
  end

  def motivo
    Crm::MetaAdsCommentAction.where(action: 'owner_private_tried').sole.ai_reason
  end

  def recusou
    registro.gravar!(comentario, 'private_reply_failed')
  end

  def entrou_na_fila
    described_class.acabou!(comentario, enviou: false)
    registro.soltar!(comentario, 'private_reply_failed')
  end

  it 'o primeiro envio, e depois outro', :aggregate_failures do
    described_class.acabou!(comentario, enviou: true)
    expect(motivo).to be_nil

    described_class.acabou!(comentario, enviou: true)
    expect(motivo).to eq(described_class::DE_NOVO)
  end

  it 'pela fila, o pedido marcado ao entrar e quando a vez acaba conta uma vez', :aggregate_failures do
    entrou_na_fila
    expect(motivo).to eq(described_class::SEM_ENVIO)

    recusou
    described_class.saiu_da_fila!(comentario, do_dono: true)
    expect(motivo).to eq(described_class::PRIMEIRA)
  end

  it 'nada chegou à Meta (a leitura falhou, o privado foi desligado na fila): a tentativa continua valendo', :aggregate_failures do
    3.times { described_class.acabou!(comentario, enviou: false) }
    described_class.saiu_da_fila!(comentario, do_dono: true)
    expect(motivo).to eq(described_class::SEM_ENVIO)

    2.times { described_class.acabou!(comentario, enviou: true) }
    expect(motivo).to eq(described_class::DE_NOVO)
  end

  it 'a Meta recusou o que o agente mandou: o pedido que parou antes não gasta a segunda tentativa, e a fila não dá outra', :aggregate_failures do
    recusou
    2.times { described_class.acabou!(comentario, enviou: false) }
    expect(motivo).to eq(described_class::PRIMEIRA)

    entrou_na_fila
    expect(motivo).to eq(described_class::PRIMEIRA)

    recusou
    described_class.saiu_da_fila!(comentario, do_dono: true)
    expect(motivo).to eq(described_class::DE_NOVO)
  end

  it 'o reenvio para todos não marca ao entrar na fila: desligado o privado antes da vez, a recusa de antes ainda conta', :aggregate_failures do
    described_class.saiu_da_fila!(comentario, do_dono: true, ja_enviou: true)
    expect(motivo).to eq(described_class::PRIMEIRA)

    recusou
    described_class.acabou!(comentario, enviou: true)
    expect(motivo).to eq(described_class::DE_NOVO)
  end

  it 'recusado o que o agente mandou e o primeiro pedido do dono: já são dois envios, e desligar o privado depois não devolve o reenvio',
     :aggregate_failures do
    recusou
    described_class.saiu_da_fila!(comentario, do_dono: true, ja_enviou: true)
    expect(motivo).to eq(described_class::DE_NOVO)

    entrou_na_fila
    described_class.saiu_da_fila!(comentario, do_dono: true, ja_enviou: true)
    expect(motivo).to eq(described_class::DE_NOVO)
  end

  it 'o primeiro envio do dono, recusado, não conta a própria recusa como a de antes' do
    recusou
    described_class.acabou!(comentario, enviou: true, ja_enviou: false)

    expect(motivo).to be_nil
  end

  it 'a vez de quem o agente pôs na fila só ganha a marca se o privado foi desligado', :aggregate_failures do
    described_class.saiu_da_fila!(comentario, do_dono: false)
    expect(Crm::MetaAdsCommentAction.where(action: 'owner_private_tried')).to be_empty

    registro.gravar!(comentario, 'kept_for_owner', motivo: registro::DESLIGADO_NA_FILA)
    described_class.saiu_da_fila!(comentario, do_dono: false)
    expect(motivo).to eq(described_class::SEM_ENVIO)
  end
end
