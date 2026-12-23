require 'rails_helper'

# A varredura das conversas por voz do Guia que ficaram sem batimento (#4086).
RSpec.describe Autonomia::Guide::VozesVigiaJob do
  let(:account) { create(:account) }

  def sessao(**atributos)
    Autonomia::Guide::SessaoDeVoz.create!({ account: account, user: create(:user, account: account), sessao_id: SecureRandom.uuid,
                                            modelo: 'gpt-live-1.2', origem_da_chave: 'hook', batimento_em: 2.minutes.ago }.merge(atributos))
  end

  it 'encerra só a que parou de dar sinal', :aggregate_failures do
    parada = sessao
    viva = sessao(batimento_em: 20.seconds.ago)
    sessao(status: 'encerrada')

    expect { described_class.perform_now }.to have_enqueued_job(Autonomia::Guide::EncerrarVozJob).with(parada.id).exactly(:once)
    expect(parada.reload).to have_attributes(status: 'encerrando', motivo: 'sem_sinal')
    expect(viva.reload.status).to eq('aberta')
  end

  it 'deixa em paz a que voltou a dar sinal durante a varredura', :aggregate_failures do
    voltou = sessao
    allow(Autonomia::Guide::SessaoDeVoz).to receive(:tirar_do_ar).and_wrap_original do |original, *args, **opcoes|
      voltou.update!(batimento_em: Time.current)
      original.call(*args, **opcoes)
    end

    expect { described_class.perform_now }.not_to have_enqueued_job(Autonomia::Guide::EncerrarVozJob)
    expect(voltou.reload.status).to eq('aberta')
  end

  it 'retoma a que ficou no meio do encerramento, sem trocar o motivo', :aggregate_failures do
    presa = sessao(status: 'encerrando', motivo: 'pessoa')

    expect { described_class.perform_now }.to have_enqueued_job(Autonomia::Guide::EncerrarVozJob).with(presa.id)
    expect(presa.reload.motivo).to eq('pessoa')
  end
end
