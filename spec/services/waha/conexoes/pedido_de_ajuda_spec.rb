require 'rails_helper'

# #3407 frente D: "Pedir ajuda" avisa a nossa equipe por e-mail, uma vez por conta, número e caso.
RSpec.describe Waha::Conexoes::PedidoDeAjuda do
  let(:account) { create(:account, name: 'Loja Exemplo') }
  let(:user) { create(:user, account: account, name: 'Ana Exemplo', email: 'ana@exemplo.test') }
  let(:inbox) { create(:inbox, account: account, name: 'Vendas') }
  let(:configurado) { { WHATSAPP_CONNECTION_HELP_EMAIL: 'equipe@exemplo.test', SMTP_ADDRESS: 'smtp.exemplo.test' } }

  def pedido(caso: 'other_account', numero: '+55 11 90000-0001', inbox: nil)
    described_class.new(account: account, user: user, caso: caso, numero: numero, inbox: inbox)
  end

  before do
    ActionMailer::Base.deliveries.clear
    %w[other_account outside].each { |caso| Redis::Alfred.delete(described_class.chave(account, '5511900000001', caso)) }
  end

  it 'manda à equipe o caso, a conta, a caixa, o número e quem pediu, com resposta para quem pediu' do
    with_modified_env(**configurado) do
      expect(pedido(inbox: inbox).enviar!).to eq(:sent)
    end

    email = ActionMailer::Base.deliveries.sole
    expect(email.to).to eq(['equipe@exemplo.test'])
    expect(email.reply_to).to eq(['ana@exemplo.test'])
    expect(email.subject).to include('+5511900000001', account.id.to_s)
    expect(email.body.to_s).to include('Loja Exemplo', "id #{account.id}", 'Vendas', "id #{inbox.id}", '+5511900000001', 'Ana Exemplo')
  end

  it 'na criação ainda não há caixa: o e-mail diz isso' do
    with_modified_env(**configurado) { pedido(caso: 'outside').enviar! }

    expect(ActionMailer::Base.deliveries.sole.body.to_s).to include(I18n.t('waha.pedido_de_ajuda.sem_caixa'))
  end

  it 'tocar de novo, ou reabrir a tela, não manda outro; outro caso do mesmo número manda' do
    with_modified_env(**configurado) do
      expect(pedido.enviar!).to eq(:sent)
      expect(pedido.enviar!).to eq(:already_sent)
      expect(described_class.enviado?(account, '5511900000001', 'other_account')).to be(true)
      expect(pedido(caso: 'outside').enviar!).to eq(:sent)
    end

    expect(ActionMailer::Base.deliveries.size).to eq(2)
  end

  it 'o envio falhou: diz, e o próximo toque tenta de novo' do
    allow(Waha::PedidoDeAjudaMailer).to receive(:with).and_raise(Net::SMTPSyntaxError.new('bad recipient'))

    with_modified_env(**configurado) do
      expect(pedido.enviar!).to eq(:failed)
      expect(described_class.enviado?(account, '5511900000001', 'other_account')).to be(false)
    end
  end

  it 'o erro de SMTP que os outros e-mails engolem chega a quem chama' do
    allow_any_instance_of(Mail::Message).to receive(:deliver).and_raise(Net::SMTPSyntaxError.new('bad recipient')) # rubocop:disable RSpec/AnyInstance

    with_modified_env(**configurado) { expect(pedido.enviar!).to eq(:failed) }
  end

  it 'sem o endereço da equipe, ou sem envio de e-mail, a tela abre a Central de Ajuda' do
    with_modified_env(WHATSAPP_CONNECTION_HELP_EMAIL: nil, SMTP_ADDRESS: 'smtp.exemplo.test') do
      expect(pedido.enviar!).to eq(:not_configured)
    end
    with_modified_env(WHATSAPP_CONNECTION_HELP_EMAIL: 'equipe@exemplo.test', SMTP_ADDRESS: nil) do
      expect(pedido.enviar!).to eq(:not_configured)
    end
    expect(ActionMailer::Base.deliveries).to be_empty
  end

  it 'só os casos que só a equipe resolve, e com número' do
    expect(pedido(caso: 'same_account')).not_to be_valido
    expect(pedido(numero: '')).not_to be_valido
    expect(pedido).to be_valido
  end

  it 'o pedido da tela continua com quem pediu e a conta depois do envio' do
    Current.user = user
    Current.account = account

    with_modified_env(**configurado) { pedido.enviar! }

    expect([Current.user, Current.account]).to eq([user, account])
  ensure
    Current.reset
  end
end
