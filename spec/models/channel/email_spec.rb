# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join 'spec/models/concerns/reauthorizable_shared.rb'

RSpec.describe Channel::Email do
  let(:channel) { create(:channel_email) }

  describe 'concerns' do
    it_behaves_like 'reauthorizable'

    context 'when prompt_reauthorization!' do
      it 'calls channel notifier mail for email' do
        admin_mailer = double
        mailer_double = double
        expect(AdministratorNotifications::ChannelNotificationsMailer).to receive(:with).and_return(admin_mailer)
        expect(admin_mailer).to receive(:email_disconnect).with(channel.inbox).and_return(mailer_double)
        expect(mailer_double).to receive(:deliver_later)
        channel.prompt_reauthorization!
      end
    end
  end

  # #3793 PR 7 (D4): a caixa que para avisa quem pode resolver, uma vez por queda, com o passo do motivo.
  describe 'aviso da queda' do
    let(:conta) { create(:account, locale: 'pt_BR') }
    let!(:admin) { create(:user, account: conta, role: :administrator) }
    let!(:agente) { create(:user, account: conta, role: :agent) }
    let(:caixa) { create(:channel_email, :microsoft_email, account: conta) }
    let(:avisos) { Autonomia::Guide::Aviso.where(account: conta) }

    it 'avisa o administrador, com urgência, quando a chave é recusada, e só na primeira vez' do
      caixa.queda!('chave_recusada')
      caixa.queda!('chave_recusada')

      aviso = avisos.find_by(user: admin)
      expect(avisos.count).to eq(1)
      expect(aviso.gravidade).to eq(Autonomia::Guide::Aviso::URGENTE)
      expect(aviso.texto).to include('a Microsoft recusou a chave', 'Renovar a chave')
      expect(aviso.sinal).to eq('inbox_id' => caixa.inbox.id)
      expect(avisos.where(user: agente)).to be_empty
    end

    it 'avisa de novo numa nova queda, depois de voltar' do
      caixa.queda!('acesso_revogado')
      caixa.reauthorized!
      travel_to(1.minute.from_now) { caixa.queda!('acesso_revogado') }

      expect(avisos.where(user: admin).count).to eq(2)
      expect(avisos.first.texto).to include('Entrar com a Microsoft')
    end

    # #3794: o aviso leva à tela do canal; quem tem integration_manage sem ver os canais não a abre e não recebe.
    it 'avisa a função que resolve e abre a tela do canal, e não a que não abre' do
      com_tela = create(:user, account: conta, role: :agent)
      sem_tela = create(:user, account: conta, role: :agent)
      { com_tela => %w[integration_manage inbox_view], sem_tela => %w[integration_manage] }.each do |user, chaves|
        user.account_users.find_by!(account: conta).update!(custom_role: create(:custom_role, account: conta, permissions: chaves))
      end

      caixa.queda!('acesso_revogado')

      expect(avisos.where(user: com_tela).count).to eq(1)
      expect(avisos.where(user: sem_tela)).to be_empty
    end

    it 'diz o passo da senha numa caixa de senha recusada' do
      senha = create(:channel_email, account: conta, imap_enabled: true)
      senha.queda!('login_recusado')

      expect(avisos.find_by(user: admin).texto).to include('Colocar a senha nova')
    end

    # #3715: a senha de envio recusada avisa uma vez, com o passo da senha de envio, sem parar a leitura.
    it 'diz o passo da senha de envio quando só as respostas não saem' do
      senha = create(:channel_email, account: conta, imap_enabled: true, smtp_enabled: true)
      senha.envio_recusado!
      senha.envio_recusado!

      expect(avisos.where(user: admin).count).to eq(1)
      expect(avisos.find_by(user: admin).texto).to include('não estão saindo', 'Colocar a senha de envio')
      expect(senha.reauthorization_required?).to be false
    end

    # #3794: a caixa marcada antes de o aviso existir (pelo contador antigo) recebe o aviso uma vez, pelo vigia.
    describe '#avisar_queda_pendente!' do
      def marcar_sem_aviso(canal)
        Redis::Alfred.set(format(Redis::Alfred::REAUTHORIZATION_REQUIRED, obj_type: 'channel_email', obj_id: canal.id), true)
      end

      it 'avisa uma vez a caixa marcada sem aviso, com o passo de entrar de novo' do
        marcar_sem_aviso(caixa)

        2.times { caixa.avisar_queda_pendente! }

        expect(avisos.where(user: admin).count).to eq(1)
        expect(avisos.find_by(user: admin).texto).to include('Entrar com a Microsoft', caixa.email)
      end

      it 'tenta de novo no minuto seguinte quando o aviso falhou' do
        marcar_sem_aviso(caixa)
        allow(Autonomia::Guide::Entrega).to receive(:new).and_raise('quebrou')
        caixa.avisar_queda_pendente!
        allow(Autonomia::Guide::Entrega).to receive(:new).and_call_original

        caixa.avisar_queda_pendente!

        expect(avisos.where(user: admin).count).to eq(1)
      end

      it 'não repete o aviso da queda que já avisou' do
        caixa.queda!('acesso_revogado')

        caixa.avisar_queda_pendente!

        expect(avisos.where(user: admin).count).to eq(1)
      end

      it 'não avisa a caixa que funciona' do
        caixa.avisar_queda_pendente!

        expect(avisos).to be_empty
      end

      # A caixa de senha marcada pelo contador antigo, sem motivo, parou por login recusado: o aviso pede a senha nova.
      it 'avisa a caixa de senha marcada sem motivo com o passo da senha nova' do
        senha = create(:channel_email, account: conta, imap_enabled: true)
        marcar_sem_aviso(senha)

        senha.avisar_queda_pendente!

        expect(senha.motivo_da_queda).to eq('login_recusado')
        expect(avisos.find_by(user: admin).texto).to include('Colocar a senha nova', 'não recebem resposta automática')
      end
    end

    it 'marca a caixa mesmo quando o aviso falha' do
      allow(Autonomia::Guide::Entrega).to receive(:new).and_raise('quebrou')

      caixa.queda!('chave_recusada')

      expect(caixa.reauthorization_required?).to be true
    end
  end

  # #3793 PR 7 (q1): a falha passageira; a leitura boa e a reconexão apagam.
  describe '#instavel!' do
    it 'guarda a primeira vez, e a leitura boa apaga' do
      channel.instavel!
      primeira = channel.instavel_desde
      travel_to(2.minutes.from_now) { channel.instavel! }

      expect(channel.instavel_desde).to eq(primeira)
      channel.conexao_ok!
      expect(channel.instavel_desde).to be_nil
    end

    it 'renova o cache das caixas só quando a marca começa e quando sai' do
      expect(channel.inbox).to receive(:update_account_cache).twice
      channel.instavel!
      channel.instavel!
      channel.conexao_ok!
      channel.conexao_ok!
    end
  end

  # #3715: a resposta que não sai aparece na tela, atrás da queda da leitura, e some com um envio bom ou ao salvar.
  describe '#envio_recusado!' do
    it 'mostra o motivo, e o envio que passa apaga' do
      channel.envio_recusado!
      expect(channel.motivo_do_aviso).to eq('envio_recusado')

      channel.envio_ok!
      expect(channel.envio_recusado?).to be false
      expect(channel.motivo_do_aviso).to be_nil
    end

    it 'fica atrás da queda da leitura, e a leitura que volta não apaga' do
      channel.envio_recusado!
      channel.queda!('login_recusado')
      expect(channel.motivo_do_aviso).to eq('login_recusado')

      channel.reauthorized!
      expect(channel.motivo_do_aviso).to eq('envio_recusado')
    end

    it 'a leitura boa do IMAP não apaga' do
      channel.envio_recusado!
      channel.conexao_ok!

      expect(channel.motivo_do_aviso).to eq('envio_recusado')
    end

    it 'não aparece depois que a caixa passa a entrar pelo Google ou pela Microsoft' do
      channel.envio_recusado!
      channel.provider = 'microsoft'

      expect(channel.motivo_do_aviso).to be_nil
    end

    it 'sai quando a senha de saída é salva' do
      channel.envio_recusado!
      channel.update!(smtp_password: 'senha-nova')

      expect(channel.envio_recusado?).to be false
    end

    it 'renova o cache das caixas só quando a marca começa e quando sai' do
      expect(channel.inbox).to receive(:update_account_cache).twice
      channel.envio_recusado!
      channel.envio_recusado!
      channel.envio_ok!
      channel.envio_ok!
    end
  end

  # #3793 PR 7 (q8, q9): só a caixa da Microsoft tem o vencimento da chave da conta.
  describe '#chave_da_conta' do
    it 'traz a chave da Microsoft da conta para a caixa da Microsoft' do
      caixa = create(:channel_email, :microsoft_email)
      app = caixa.account.email_oauth_apps.create!(provider: 'microsoft', client_id: SecureRandom.uuid, client_secret: SecureRandom.hex(20))

      expect(caixa.chave_da_conta).to eq(app)
      expect(channel.chave_da_conta).to be_nil
    end
  end

  it 'has a valid name' do
    expect(channel.name).to eq('Email')
  end

  context 'when microsoft?' do
    it 'returns false' do
      expect(channel.microsoft?).to be(false)
    end

    it 'returns true' do
      channel.provider = 'microsoft'
      expect(channel.microsoft?).to be(true)
    end
  end

  context 'when google?' do
    it 'returns false' do
      expect(channel.google?).to be(false)
    end

    it 'returns true' do
      channel.provider = 'google'
      expect(channel.google?).to be(true)
    end
  end
end
