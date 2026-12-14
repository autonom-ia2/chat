require 'rails_helper'

# D11 (#3793): o segredo da chave da Microsoft vence; o Guia avisa os administradores 30 dias antes e, urgente, 7 dias antes.
RSpec.describe EmailOauth::AvisoDeVencimento do
  let(:conta) { create(:account, locale: 'pt_BR') }
  let!(:admin) { create(:user, account: conta, role: :administrator) }
  let!(:agente) { create(:user, account: conta, role: :agent) }
  let(:hoje) { Time.zone.parse('2026-12-12 11:30') }
  let(:avisos) { Autonomia::Guide::Aviso.where(account: conta) }

  before { create(:channel_email, :microsoft_email, account: conta) }

  def chave(vence_em, provider: 'microsoft')
    conta.email_oauth_apps.create!(provider: provider, client_id: SecureRandom.uuid, client_secret: SecureRandom.hex(20),
                                   segredo_vence_em: vence_em&.iso8601)
  end

  def rodar(momento = hoje)
    described_class.new(agora: momento).call
  end

  it 'avisa os administradores 30 dias antes, sem urgência e sem sino' do
    chave(hoje.to_date + 30)
    rodar

    aviso = avisos.find_by(user: admin)
    expect(aviso.gravidade).to eq('agir')
    expect(aviso.texto).to include('vence em 30 dias', '11/01/2027')
    expect(Notification.where(user: admin, notification_type: :guide_alert)).to be_empty
    expect(avisos.where(user: agente)).to be_empty
  end

  it 'avisa uma vez por marco: 30 dias antes e, urgente, 7 dias antes' do
    app = chave(hoje.to_date + 30)
    rodar
    rodar(hoje + 1.day)
    rodar(hoje + 23.days)
    rodar(hoje + 24.days)

    expect(avisos.where(user: admin).pluck(:gravidade)).to contain_exactly('agir', Autonomia::Guide::Aviso::URGENTE)
    expect(avisos.where(user: admin).pluck(:sinal)).to all(eq('email_oauth_app_id' => app.id))
    expect(Notification.where(user: admin, notification_type: :guide_alert).count).to eq(1)
  end

  it 'avisa de novo quando a chave é trocada por um segredo com outra validade' do
    app = chave(hoje.to_date + 5)
    rodar
    app.update!(client_secret: SecureRandom.hex(20), segredo_vence_em: (hoje.to_date + 6).iso8601)
    rodar

    expect(avisos.where(user: admin).count).to eq(2)
  end

  def gastar_o_orcamento(momento)
    3.times do |indice|
      Autonomia::Guide::Entrega.new(conta, agora: momento)
                               .send(:entregar, admin, chave: "outro:#{momento.to_date}:#{indice}", gravidade: 'agir', sinal: {}, texto: 'x')
    end
  end

  it 'o aviso de 30 dias adiado pelo orçamento chega no resumo do dia seguinte, mesmo sem o pulso e com o orçamento gasto' do
    gastar_o_orcamento(hoje)
    chave(hoje.to_date + 30)
    rodar
    adiado = avisos.where(user: admin).where('chave LIKE ?', 'segredo_do_email:%').first
    expect(adiado.estado).to eq(Autonomia::Guide::Aviso::ADIADO)

    gastar_o_orcamento(hoje + 1.day)
    rodar(hoje + 1.day)

    resumo = avisos.where(user: admin).where('chave LIKE ?', 'resumo:%').first
    expect(resumo.estado).to eq(Autonomia::Guide::Aviso::NOVO)
    expect(Autonomia::Guide::Entrega.new(conta, agora: hoje + 1.day).send(:entregues_hoje, admin)).to eq(3)
    expect(resumo.texto).to include('vence em 30 dias')
    expect(adiado.reload.estado).to eq(Autonomia::Guide::Aviso::RESUMIDO)
  end

  it 'não avisa conta sem caixa de e-mail da Microsoft' do
    outra = create(:account)
    create(:user, account: outra, role: :administrator)
    outra.email_oauth_apps.create!(provider: 'microsoft', client_id: SecureRandom.uuid, client_secret: SecureRandom.hex(20),
                                   segredo_vence_em: (hoje.to_date + 3).iso8601)
    rodar

    expect(Autonomia::Guide::Aviso.where(account: outra)).to be_empty
  end

  it 'com a data estimada ("Não sei"), diz que pode vencer e pede para conferir' do
    chave(hoje.to_date + 30).update!(segredo_vence_estimado: true)
    rodar

    expect(avisos.find_by(user: admin).texto).to include('pode vencer em 30 dias', 'conferir')
  end

  it 'diz hoje e amanhã' do
    chave(hoje.to_date + 1)
    rodar

    expect(avisos.find_by(user: admin).texto).to include('vence amanhã')
  end

  it 'não avisa longe do vencimento, depois de vencido, sem data nem para o Google' do
    chave(hoje.to_date + 31)
    conta.email_oauth_apps.create!(provider: 'google', client_id: SecureRandom.uuid, client_secret: SecureRandom.hex(20),
                                   segredo_vence_em: (hoje.to_date + 3).iso8601)
    rodar
    rodar(hoje + 40.days)

    expect(avisos).to be_empty
  end
end
