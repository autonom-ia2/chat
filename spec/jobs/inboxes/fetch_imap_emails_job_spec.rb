require 'rails_helper'

RSpec.describe Inboxes::FetchImapEmailsJob do
  include ActiveJob::TestHelper
  include ActionMailbox::TestHelper

  let(:account) { create(:account) }
  let(:imap_email_channel) { create(:channel_email, :imap_email, account: account) }
  let(:channel_with_imap_disabled) { create(:channel_email, :imap_email, imap_enabled: false, account: account) }
  let(:microsoft_imap_email_channel) { create(:channel_email, :microsoft_email) }

  describe '#perform' do
    it 'enqueues the job' do
      expect do
        described_class.perform_later(imap_email_channel, 1)
      end.to have_enqueued_job(described_class).on_queue('scheduled_jobs')
    end

    context 'when IMAP is disabled' do
      it 'does not fetch emails' do
        expect(Imap::FetchEmailService).not_to receive(:new)
        expect(Imap::MicrosoftFetchEmailService).not_to receive(:new)
        described_class.perform_now(channel_with_imap_disabled)
      end
    end

    context 'when IMAP reauthorization is required' do
      it 'does not fetch emails' do
        10.times do
          imap_email_channel.authorization_error!
        end

        expect(Imap::FetchEmailService).not_to receive(:new)
        # Confirm the imap_enabled flag is true to avoid false positives.
        expect(imap_email_channel.imap_enabled?).to be true

        described_class.perform_now(imap_email_channel)
      end
    end

    context 'when the channel is regular imap' do
      it 'calls the imap fetch service' do
        fetch_service = double
        allow(Imap::FetchEmailService).to receive(:new).with(channel: imap_email_channel, interval: 1).and_return(fetch_service)
        allow(fetch_service).to receive(:perform).and_return([])

        described_class.perform_now(imap_email_channel)
        expect(fetch_service).to have_received(:perform)
      end

      it 'calls the imap fetch service with the correct interval' do
        fetch_service = double
        allow(Imap::FetchEmailService).to receive(:new).with(channel: imap_email_channel, interval: 4).and_return(fetch_service)
        allow(fetch_service).to receive(:perform).and_return([])

        described_class.perform_now(imap_email_channel, 4)
        expect(fetch_service).to have_received(:perform)
      end
    end

    context 'when the channel is Microsoft' do
      it 'calls the Microsoft fetch service' do
        fetch_service = double
        allow(Imap::MicrosoftFetchEmailService).to receive(:new).with(channel: microsoft_imap_email_channel, interval: 1).and_return(fetch_service)
        allow(fetch_service).to receive(:perform).and_return([])

        described_class.perform_now(microsoft_imap_email_channel)
        expect(fetch_service).to have_received(:perform)
      end
    end

    context 'when IMAP OAuth errors out' do
      it 'marks the connection as requiring authorization' do
        error_response = double
        oauth_error = OAuth2::Error.new(error_response)

        allow(Imap::MicrosoftFetchEmailService).to receive(:new)
          .with(channel: microsoft_imap_email_channel, interval: 1)
          .and_raise(oauth_error)

        allow(Redis::Alfred).to receive(:incr)

        expect(Redis::Alfred).to receive(:incr)
          .with("AUTHORIZATION_ERROR_COUNT:channel_email:#{microsoft_imap_email_channel.id}")

        described_class.perform_now(microsoft_imap_email_channel)
      end
    end

    # #3794 (D14) — depois de uma queda, a leitura volta até a última leitura completa.
    context 'when reading after a gap' do
      let(:fetch_service) { instance_double(Imap::FetchEmailService, perform: []) }
      let(:marca) { format(Redis::Alfred::EMAIL_ULTIMA_LEITURA, channel_id: imap_email_channel.id) }

      it 'reads back to the day of the last complete read' do
        Redis::Alfred.set(marca, 3.days.ago.to_i)
        allow(Imap::FetchEmailService).to receive(:new).with(channel: imap_email_channel, interval: 4).and_return(fetch_service)

        described_class.perform_now(imap_email_channel)

        expect(fetch_service).to have_received(:perform)
        expect(Redis::Alfred.get(marca).to_i).to be_within(5).of(Time.current.to_i)
      end

      it 'never reads back more than 90 days' do
        Redis::Alfred.set(marca, 200.days.ago.to_i)

        expect(imap_email_channel.dias_para_ler).to eq(90)
      end

      # #3794: a caixa que parou antes de a marca existir lê desde o último e-mail que chegou nela.
      it 'reads back to the last email received when there is no mark' do
        create(:message, inbox: imap_email_channel.inbox, account: imap_email_channel.account, message_type: :incoming,
                         created_at: 45.days.ago)

        expect(imap_email_channel.dias_para_ler).to eq(46)
      end

      it 'reads one day back on a new mailbox' do
        expect(imap_email_channel.dias_para_ler).to eq(1)
      end

      it 'keeps the mark when the round stopped at the message cap' do
        Redis::Alfred.set(marca, 3.days.ago.to_i)
        allow(Imap::FetchEmailService).to receive(:new).and_return(instance_double(Imap::FetchEmailService, perform: [], cortada?: true))

        described_class.perform_now(imap_email_channel)

        expect(imap_email_channel.dias_para_ler).to eq(4)
      end

      it 'keeps the mark when an email failed to enter' do
        Redis::Alfred.set(marca, 3.days.ago.to_i)
        allow(Imap::FetchEmailService).to receive(:new)
          .and_return(instance_double(Imap::FetchEmailService, perform: [Mail.new(message_id: '<falhou@exemplo.com>')], cortada?: false))
        mailbox = instance_double(Imap::ImapMailbox)
        allow(mailbox).to receive(:process).and_raise('quebrou')
        allow(Imap::ImapMailbox).to receive(:new).and_return(mailbox)

        described_class.perform_now(imap_email_channel)

        expect(imap_email_channel.dias_para_ler).to eq(4)
      end
    end

    # #3794 — o que cada falha faz com a caixa.
    context 'when the connection fails' do
      let(:microsoft_channel) { create(:channel_email, :microsoft_email) }

      def erro_do_oauth(status:, codigo: nil)
        OAuth2::Error.new(instance_double(OAuth2::Response, status: status, parsed: codigo ? { 'error' => codigo } : nil, body: ''))
      end

      def falhar_com(erro)
        allow(Imap::MicrosoftFetchEmailService).to receive(:new).and_raise(erro)
        described_class.perform_now(microsoft_channel)
      end

      it 'marks the mailbox at once, with the reason, when the app key is refused' do
        falhar_com(erro_do_oauth(status: 401, codigo: 'invalid_client'))

        expect(microsoft_channel.reauthorization_required?).to be true
        expect(microsoft_channel.motivo_da_queda).to eq('chave_recusada')
      end

      it 'marks the mailbox at once when the informed server falls in the internal network (#3836)' do
        allow(Imap::FetchEmailService).to receive(:new).and_raise(EmailConexao::ServidorInformado::Recusado)

        described_class.perform_now(imap_email_channel)

        expect(imap_email_channel.reauthorization_required?).to be true
        expect(imap_email_channel.motivo_da_queda).to eq('servidor_recusado')
      end

      it 'does not count a provider outage' do
        falhar_com(erro_do_oauth(status: 503))

        expect(microsoft_channel.authorization_error_count).to eq(0)
        expect(microsoft_channel.reauthorization_required?).to be false
      end

      # #3793 PR 7 (q1): a falha passageira fica anotada desde a primeira vez, para a tela dizer que volta sozinha.
      it 'notes a provider outage as passing instability since the first failure' do
        falhar_com(erro_do_oauth(status: 503))
        primeira = microsoft_channel.instavel_desde
        travel_to(5.minutes.from_now) { falhar_com(erro_do_oauth(status: 503)) }

        expect(primeira).to be_present
        expect(microsoft_channel.instavel_desde).to eq(primeira)
      end

      it 'notes a network failure of a password mailbox as passing instability' do
        allow(Imap::FetchEmailService).to receive(:new).and_raise(Errno::ECONNRESET)

        described_class.perform_now(imap_email_channel)

        expect(imap_email_channel.instavel_desde).to be_present
        expect(imap_email_channel.reauthorization_required?).to be false
      end

      it 'marks invalid_grant only on the second one in a row (the first may be the token rotation race)' do
        falhar_com(erro_do_oauth(status: 400, codigo: 'invalid_grant'))
        expect(microsoft_channel.reauthorization_required?).to be false

        falhar_com(erro_do_oauth(status: 400, codigo: 'invalid_grant'))
        expect(microsoft_channel.motivo_da_queda).to eq('acesso_revogado')
      end

      it 'marks a password mailbox at once when the server refuses the login with an authentication code' do
        texto = Net::IMAP::ResponseText.new(Net::IMAP::ResponseCode.new('AUTHENTICATIONFAILED', nil), 'Invalid credentials')
        allow(Imap::FetchEmailService).to receive(:new)
          .and_raise(Imap::LoginRecusado.new(Net::IMAP::TaggedResponse.new('A1', 'NO', texto, '')))

        described_class.perform_now(imap_email_channel)

        expect(imap_email_channel.motivo_da_queda).to eq('login_recusado')
      end

      it 'only logs a login refusal of a Microsoft or Google mailbox, as before' do
        texto = Net::IMAP::ResponseText.new(Net::IMAP::ResponseCode.new('AUTHENTICATIONFAILED', nil), 'Invalid credentials')
        allow(Imap::MicrosoftFetchEmailService).to receive(:new)
          .and_raise(Imap::LoginRecusado.new(Net::IMAP::TaggedResponse.new('A1', 'NO', texto, '')))

        described_class.perform_now(microsoft_channel)

        expect(microsoft_channel.reauthorization_required?).to be false
        # #3793 PR 7: mas conta como instável, para a tela avisar se durar.
        expect(microsoft_channel.instavel_desde).to be_present
      end

      # #3793 PR 7: o pedido do token saiu com o segredo antigo, e a chave foi renovada no meio da leitura.
      it 'does not stop the mailbox when the account key was saved during this read' do
        microsoft_channel.account.email_oauth_apps.create!(provider: 'microsoft', client_id: SecureRandom.uuid,
                                                           client_secret: SecureRandom.hex(20))
        allow(Imap::MicrosoftFetchEmailService).to receive(:new) do
          microsoft_channel.account.email_oauth_apps.find_by(provider: 'microsoft').update!(client_secret: SecureRandom.hex(20))
          raise erro_do_oauth(status: 401, codigo: 'invalid_client')
        end

        described_class.perform_now(microsoft_channel)

        expect(microsoft_channel.reauthorization_required?).to be false
        expect(microsoft_channel.instavel_desde).to be_present
      end

      it 'only logs a login refusal without an authentication code' do
        texto = Net::IMAP::ResponseText.new(nil, 'Too many connections')
        allow(Imap::FetchEmailService).to receive(:new)
          .and_raise(Imap::LoginRecusado.new(Net::IMAP::TaggedResponse.new('A1', 'NO', texto, '')))

        described_class.perform_now(imap_email_channel)

        expect(imap_email_channel.authorization_error_count).to eq(0)
        expect(imap_email_channel.reauthorization_required?).to be false
      end

      # #3794: o token venceu e não há refresh_token. Antes ia só para o Sentry, e a caixa parava calada.
      context 'when the mailbox has no refresh token' do
        before do
          allow(EmailConexao::ServidorInformado).to receive(:imap).and_return(instance_double(Net::IMAP, disconnect: nil))
        end

        def sem_refresh_token(access_token:)
          microsoft_channel.update!(provider_config: { 'access_token' => access_token, 'expires_on' => (Time.zone.now - 3600).to_s })
        end

        it 'marks the mailbox at once, to sign in again, when the token expired' do
          sem_refresh_token(access_token: SecureRandom.hex)

          described_class.perform_now(microsoft_channel)

          expect(microsoft_channel.reload.reauthorization_required?).to be true
          expect(microsoft_channel.motivo_da_queda).to eq('acesso_revogado')
        end

        it 'marks the mailbox, instead of crashing, when the stored token is blank' do
          sem_refresh_token(access_token: '')
          allow(ChatwootExceptionTracker).to receive(:new).and_call_original

          described_class.perform_now(microsoft_channel)

          expect(microsoft_channel.reload.motivo_da_queda).to eq('acesso_revogado')
          expect(ChatwootExceptionTracker).not_to have_received(:new)
        end

        it 'warns whoever can fix it once, with the step to sign in again' do
          sem_refresh_token(access_token: SecureRandom.hex)
          entrega = instance_double(Autonomia::Guide::Entrega, email_parado!: nil)
          allow(Autonomia::Guide::Entrega).to receive(:new).and_return(entrega)

          2.times { described_class.perform_now(microsoft_channel) }

          expect(entrega).to have_received(:email_parado!).with(microsoft_channel.inbox, 'acesso_revogado').once
        end

        it 'does not stop a mailbox reconnected during this read' do
          sem_refresh_token(access_token: SecureRandom.hex)
          allow(Imap::MicrosoftFetchEmailService).to receive(:new) do
            # Outra instância, como o callback do login: só o reload do job enxerga o refresh_token novo.
            outra = Channel::Email.find(microsoft_channel.id)
            outra.update!(provider_config: outra.provider_config.merge('refresh_token' => SecureRandom.hex))
            raise BaseRefreshOauthTokenService::SemRefreshToken, 'A refresh_token is not available'
          end

          described_class.perform_now(microsoft_channel)

          expect(microsoft_channel.reload.reauthorization_required?).to be false
        end
      end

      it 'clears the reason when the mailbox is reconnected' do
        falhar_com(erro_do_oauth(status: 401, codigo: 'invalid_client'))
        microsoft_channel.reauthorized!

        expect(Redis::Alfred.get("EMAIL_MOTIVO_DA_QUEDA:#{microsoft_channel.id}")).to be_nil
      end
    end

    context 'when a read succeeds after earlier failures' do
      it 'starts the counter over' do
        3.times { imap_email_channel.authorization_error! }
        fetch_service = instance_double(Imap::FetchEmailService, perform: [])
        allow(Imap::FetchEmailService).to receive(:new).and_return(fetch_service)

        described_class.perform_now(imap_email_channel)

        expect(imap_email_channel.authorization_error_count).to eq(0)
      end
    end

    context 'when the fetch service returns the email objects' do
      let(:inbound_mail) { instance_double(Mail::Message, message_id: 'message-id') }
      let(:failure_cache_key) { "email_failures:#{inbound_mail.message_id}" }
      let(:second_inbound_mail) { instance_double(Mail::Message, message_id: 'second-message-id') }
      let(:second_failure_cache_key) { "email_failures:#{second_inbound_mail.message_id}" }
      let(:mailbox) { double }
      let(:exception_tracker) { double }
      let(:fetch_service) { double }

      before do
        allow(Imap::ImapMailbox).to receive(:new).and_return(mailbox)
        allow(ChatwootExceptionTracker).to receive(:new).and_return(exception_tracker)

        allow(Imap::FetchEmailService).to receive(:new).with(channel: imap_email_channel, interval: 1).and_return(fetch_service)
        allow(fetch_service).to receive(:perform).and_return([inbound_mail])
      end

      after do
        Rails.cache.delete(failure_cache_key)
        Rails.cache.delete(second_failure_cache_key)
      end

      it 'calls the mailbox to create emails' do
        allow(mailbox).to receive(:process)

        expect(Imap::FetchEmailService).to receive(:new).with(channel: imap_email_channel, interval: 1).and_return(fetch_service)
        expect(fetch_service).to receive(:perform).and_return([inbound_mail])
        expect(mailbox).to receive(:process).with(inbound_mail, imap_email_channel)

        described_class.perform_now(imap_email_channel)
      end

      it 'marks the email as failed when processing times out' do
        allow(Timeout).to receive(:timeout).and_raise(Timeout::Error)
        allow(Rails.cache).to receive(:read).and_call_original
        allow(Rails.cache).to receive(:read).with(failure_cache_key).and_return(nil)

        expect(Rails.cache).to receive(:write).with(failure_cache_key, 1, expires_in: 6.hours)

        described_class.perform_now(imap_email_channel)
      end

      it 'continues processing remaining emails when one email fails' do
        allow(fetch_service).to receive(:perform).and_return([inbound_mail, second_inbound_mail])
        allow(mailbox).to receive(:process).with(inbound_mail, imap_email_channel).and_raise(StandardError)
        allow(mailbox).to receive(:process).with(second_inbound_mail, imap_email_channel)
        allow(exception_tracker).to receive(:capture_exception)

        described_class.perform_now(imap_email_channel)

        expect(mailbox).to have_received(:process).with(second_inbound_mail, imap_email_channel)
      end

      it 'skips emails that have failed multiple times recently' do
        allow(Rails.cache).to receive(:read).and_call_original
        allow(Rails.cache).to receive(:read).with(failure_cache_key).and_return(3)

        expect(mailbox).not_to receive(:process)

        described_class.perform_now(imap_email_channel)
      end

      it 'logs errors if mailbox returns errors' do
        allow(mailbox).to receive(:process).and_raise(StandardError)

        expect(exception_tracker).to receive(:capture_exception)

        described_class.perform_now(imap_email_channel)
      end
    end
  end
end
