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

  it 'o pedido que foi para a fila conta uma vez; o seguinte é que é outro', :aggregate_failures do
    entrou_na_fila
    described_class.terminou!(comentario)
    described_class.saiu_da_fila!(comentario)
    expect(marca.sole.ai_reason).to be_nil

    registro.soltar!(comentario, 'private_reply_waiting')
    travel_to(1.minute.from_now) do
      entrou_na_fila
      described_class.saiu_da_fila!(comentario)
    end
    expect(marca.sole.ai_reason).to eq(described_class::DE_NOVO)
  end

  it 'fora da fila, o segundo pedido já é outro' do
    2.times { described_class.terminou!(comentario) }

    expect(marca.sole.ai_reason).to eq(described_class::DE_NOVO)
  end

  it 'desligado o privado na fila, o pedido não conta; o de antes, que foi mandado, continua contando', :aggregate_failures do
    entrou_na_fila
    described_class.terminou!(comentario)
    registro.gravar!(comentario, 'kept_for_owner', motivo: registro::DESLIGADO_NA_FILA)
    described_class.saiu_da_fila!(comentario)
    expect(marca).to be_empty

    described_class.terminou!(comentario)
    marca.update_all(at: 1.hour.ago, ai_reason: nil) # rubocop:disable Rails/SkipsModelValidations
    described_class.saiu_da_fila!(comentario)
    expect(marca.count).to eq(1)
  end
end
