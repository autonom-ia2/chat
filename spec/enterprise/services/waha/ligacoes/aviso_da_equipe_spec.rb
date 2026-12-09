require 'rails_helper'

describe Waha::Ligacoes::AvisoDaEquipe do
  let(:inbox) { create(:inbox) }

  after do
    %w[disco atrasada].each { |problema| ::Redis::Alfred.delete("waha:ligacao:aviso:#{problema}:#{inbox.id}") }
  end

  def avisar(evento)
    described_class.new(inbox, evento).avisar
  end

  it 'sem o endereço da equipe configurado, nada sai e a conversa não diz que ela foi avisada' do
    with_modified_env(WAHA_CALLS_ALERT_EMAIL: nil) do
      expect { expect(avisar('reason' => 'disk_full')).to be(false) }.not_to have_enqueued_mail(Waha::Ligacoes::AvisoDaEquipeMailer)
    end
  end

  it 'gravação sem problema não avisa ninguém' do
    with_modified_env(WAHA_CALLS_ALERT_EMAIL: 'equipe@example.com') do
      expect(avisar('status' => 'skipped', 'reason' => 'not_answered')).to be(false)
    end
  end

  it 'um e-mail por problema e caixa na janela, não um por ligação' do
    with_modified_env(WAHA_CALLS_ALERT_EMAIL: 'equipe@example.com') do
      expect { avisar('health' => { 'accepting' => false }) }
        .to have_enqueued_mail(Waha::Ligacoes::AvisoDaEquipeMailer, :problema)
      expect { expect(avisar('reason' => 'disk_full')).to be(true) }.not_to have_enqueued_mail(Waha::Ligacoes::AvisoDaEquipeMailer)
      expect { avisar('overdue' => true) }.to have_enqueued_mail(Waha::Ligacoes::AvisoDaEquipeMailer, :problema)
    end
  end

  it 'o e-mail diz a conta, a caixa e a saúde do motor, para o endereço da equipe' do
    with_modified_env(WAHA_CALLS_ALERT_EMAIL: 'equipe@example.com', SMTP_ADDRESS: 'smtp.example.com') do
      email = Waha::Ligacoes::AvisoDaEquipeMailer.with(account: inbox.account).problema(inbox, 'disco', { 'usedBytes' => 10, 'from' => 'x' })

      expect(email.to).to eq(['equipe@example.com'])
      expect(email.body.encoded).to include("inbox #{inbox.id}", 'usedBytes: 10')
      expect(email.body.encoded).not_to include('from: x')
    end
  end
end
