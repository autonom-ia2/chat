require 'rails_helper'

RSpec.describe Imap::QuedaDaConexao do
  def erro_do_oauth(status:, codigo: nil)
    resposta = instance_double(OAuth2::Response, status: status, parsed: codigo ? { 'error' => codigo } : nil, body: '')
    OAuth2::Error.new(resposta)
  end

  def login_recusado(codigo)
    texto = Net::IMAP::ResponseText.new(codigo && Net::IMAP::ResponseCode.new(codigo, nil), 'recusado')
    Imap::LoginRecusado.new(Net::IMAP::TaggedResponse.new('A1', 'NO', texto, ''))
  end

  describe '.do_oauth' do
    it 'treats the provider being down or busy as passing' do
      expect(described_class.do_oauth(erro_do_oauth(status: 503))).to eq(:passageira)
      expect(described_class.do_oauth(erro_do_oauth(status: 429))).to eq(:passageira)
      expect(described_class.do_oauth(erro_do_oauth(status: 400, codigo: 'temporarily_unavailable'))).to eq(:passageira)
    end

    it 'says the app key was refused when the client is invalid (expired Microsoft secret, deleted Google client)' do
      expect(described_class.do_oauth(erro_do_oauth(status: 401, codigo: 'invalid_client'))).to eq('chave_recusada')
      expect(described_class.do_oauth(erro_do_oauth(status: 401, codigo: 'deleted_client'))).to eq('chave_recusada')
    end

    it 'says the access was revoked on invalid_grant' do
      expect(described_class.do_oauth(erro_do_oauth(status: 400, codigo: 'invalid_grant'))).to eq('acesso_revogado')
    end

    it 'leaves anything else to the counter' do
      expect(described_class.do_oauth(erro_do_oauth(status: 400, codigo: 'invalid_request'))).to be_nil
      expect(described_class.do_oauth(OAuth2::Error.new(double))).to be_nil
    end
  end

  describe '.do_login' do
    it 'marks the refusal only with an authentication response code' do
      expect(described_class.do_login(login_recusado('AUTHENTICATIONFAILED'))).to eq('login_recusado')
      expect(described_class.do_login(login_recusado('AUTHORIZATIONFAILED'))).to eq('login_recusado')
      expect(described_class.do_login(login_recusado('UNAVAILABLE'))).to be_nil
      expect(described_class.do_login(login_recusado(nil))).to be_nil
    end
  end
end
