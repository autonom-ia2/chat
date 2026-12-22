require 'rails_helper'

# #4039: quem passa pela fila do limite é marcado ao entrar e quando a vez acaba. É um pedido só.
RSpec.describe Crm::MetaAds::ComentariosIa::MarcaDoPedido do
  let(:account) { create(:account) }
  let(:registro) { Crm::MetaAds::ComentariosIa::Registro }
  let(:comentario) do
    Crm::MetaAds::ComentariosIa::Comentario.new(network: 'instagram', account_id: account.id, comment_id: 'c-1', ad_id: '120')
  end
  let(:marca) { Crm::MetaAdsCommentAction.where(action: 'owner_private_tried') }

  def entrou_na_fila
    registro.gravar_esperas!(account.id, [[comentario, '{}']])
  end

  def saiu_da_fila(do_dono: true)
    described_class.saiu_da_fila!(comentario, do_dono: do_dono)
    registro.soltar!(comentario, 'private_reply_waiting')
  end

  def desligou
    registro.gravar!(comentario, 'kept_for_owner', motivo: registro::DESLIGADO_NA_FILA)
    saiu_da_fila
    registro.soltar!(comentario, 'kept_for_owner')
  end

  it 'o pedido que foi para a fila conta uma vez; o seguinte é que é outro', :aggregate_failures do
    entrou_na_fila
    described_class.terminou!(comentario)
    saiu_da_fila
    expect(marca.sole.ai_reason).to be_nil

    travel_to(1.minute.from_now) do
      entrou_na_fila
      saiu_da_fila
    end
    expect(marca.sole.ai_reason).to eq(described_class::DE_NOVO)
  end

  it 'fora da fila, o segundo pedido já é outro' do
    2.times { described_class.terminou!(comentario) }

    expect(marca.sole.ai_reason).to eq(described_class::DE_NOVO)
  end

  it 'a vez de quem o agente pôs na fila não é pedido do dono' do
    entrou_na_fila
    saiu_da_fila(do_dono: false)

    expect(marca).to be_empty
  end

  it 'desligado o privado na fila, nada foi mandado: o pedido seguinte é o primeiro, e só o outro depois dele é de novo', :aggregate_failures do
    entrou_na_fila
    described_class.terminou!(comentario)
    desligou
    expect(marca.sole.ai_reason).to eq(described_class::SEM_ENVIO)

    travel_to(1.minute.from_now) do
      entrou_na_fila
      described_class.terminou!(comentario)
      saiu_da_fila
    end
    expect(marca.sole.ai_reason).to eq(described_class::PRIMEIRA)

    travel_to(2.minutes.from_now) { described_class.terminou!(comentario) }
    expect(marca.sole.ai_reason).to eq(described_class::DE_NOVO)
  end

  it 'desligado o privado na fila, o pedido de antes, que terminou, continua valendo' do
    travel_to(1.hour.ago) { described_class.terminou!(comentario) }
    entrou_na_fila
    desligou

    expect(marca.sole.ai_reason).to be_nil
  end
end
