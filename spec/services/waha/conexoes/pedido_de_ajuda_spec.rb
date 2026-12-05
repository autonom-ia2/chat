require 'rails_helper'

# #3407 frente D: "Pedir ajuda" avisa a nossa equipe por e-mail, uma vez por conta, número e caso, e só no caso que o motor confirma.
RSpec.describe Waha::Conexoes::PedidoDeAjuda do
  include_context 'with motor do whatsapp'

  let(:account) { create(:account, name: 'Loja Exemplo') }
  # O e-mail mostra o nome que o painel mostra (available_name, que prefere o nome de exibição).
  let(:user) { create(:user, account: account, name: 'Ana Silva', display_name: 'Ana Exemplo', email: 'ana@exemplo.test') }
  let(:numero) { '5511900000001' }
  let(:configurado) { { WHATSAPP_CONNECTION_HELP_EMAIL: 'equipe@exemplo.test', SMTP_ADDRESS: 'smtp.exemplo.test' } }

  def pedido(caso: 'other_account', telefone: '+55 11 90000-0001', inbox: nil)
    described_class.new(account: account, user: user, caso: caso, numero: telefone, inbox: inbox)
  end

  # O número numa caixa de outra conta.
  def em_outra_conta!
    create(:channel_api, account: create(:account), additional_attributes: { 'provider' => 'waha', 'session' => numero })
  end

  # O número no motor, com o conector de outro sistema.
  def em_outro_sistema!
    motor.criar!(numero)
    motor.apps['de_fora'] = { 'id' => 'de_fora', 'session' => numero, 'app' => 'chatwoot', 'config' => { 'url' => 'https://outro.example' } }
  end

  before do
    ActionMailer::Base.deliveries.clear
    Redis::Alfred.delete("waha:pedido_de_ajuda:hora:#{account.id}")
    %w[other_account outside].each { |caso| Redis::Alfred.delete(described_class.chave(account, numero, caso)) }
  end

  it 'manda à equipe o caso, a conta, a caixa, o número e quem pediu, com resposta para quem pediu' do
    em_outra_conta!
    caixa = create(:inbox, account: account, name: 'Vendas')

    with_modified_env(**configurado) { expect(pedido(inbox: caixa).enviar!).to eq(:sent) }

    email = ActionMailer::Base.deliveries.sole
    expect(email.to).to eq(['equipe@exemplo.test'])
    expect(email.reply_to).to eq(['ana@exemplo.test'])
    expect(email.subject).to include("+#{numero}", account.id.to_s)
    expect(email.body.to_s).to include('Loja Exemplo', "id #{account.id}", 'Vendas', "id #{caixa.id}", "+#{numero}", 'Ana Exemplo')
  end

  it 'outro sistema, na criação: o motor confirma, e o e-mail diz que a caixa ainda não existe' do
    em_outro_sistema!

    with_modified_env(**configurado) { expect(pedido(caso: 'outside').enviar!).to eq(:sent) }

    expect(ActionMailer::Base.deliveries.sole.body.to_s).to include(I18n.t('waha.pedido_de_ajuda.sem_caixa'))
  end

  it 'tocar de novo, ou reabrir a tela, não manda outro' do
    em_outra_conta!

    with_modified_env(**configurado) do
      expect(pedido.enviar!).to eq(:sent)
      expect(pedido.enviar!).to eq(:already_sent)
    end

    expect(described_class.enviado?(account, numero, 'other_account')).to be(true)
    expect(ActionMailer::Base.deliveries.size).to eq(1)
  end

  it 'o caso que o motor não confirma não manda nada: o pedido da tela não escolhe o número à toa' do
    with_modified_env(**configurado) do
      expect(pedido.enviar!).to eq(:not_this_case)
      expect(pedido(caso: 'outside').enviar!).to eq(:not_this_case)
      expect(pedido(caso: 'same_account').enviar!).to eq(:not_this_case)
      expect(pedido(telefone: '').enviar!).to eq(:not_this_case)
    end
    expect(ActionMailer::Base.deliveries).to be_empty
  end

  it 'cada conta manda no máximo alguns avisos por hora' do
    numeros = (1..described_class::POR_HORA + 1).map { |final| "55119000001#{format('%02d', final)}" }
    numeros.each do |outro|
      Redis::Alfred.delete(described_class.chave(account, outro, 'other_account'))
      create(:channel_api, account: create(:account), additional_attributes: { 'provider' => 'waha', 'session' => outro })
    end

    resultados = with_modified_env(**configurado) { numeros.map { |outro| pedido(telefone: outro).enviar! } }

    expect(resultados).to eq(Array.new(described_class::POR_HORA, :sent) + [:limit_reached])
  end

  it 'o erro de SMTP que os outros e-mails engolem chega aqui: a tela diz, e o próximo toque tenta de novo' do
    em_outra_conta!
    allow_any_instance_of(Mail::Message).to receive(:deliver).and_raise(Net::SMTPSyntaxError.new('bad recipient')) # rubocop:disable RSpec/AnyInstance

    with_modified_env(**configurado) { expect(pedido.enviar!).to eq(:failed) }

    expect(described_class.enviado?(account, numero, 'other_account')).to be(false)
  end

  it 'o envio tem prazo curto no SMTP, porque sai no meio do pedido da tela' do
    em_outra_conta!

    with_modified_env(**configurado) { pedido.enviar! }

    expect(ActionMailer::Base.deliveries.sole.delivery_method.settings).to include(open_timeout: 5, read_timeout: 10)
  end

  it 'sem o endereço da equipe, ou sem envio de e-mail, a tela abre a Central de Ajuda' do
    em_outra_conta!

    with_modified_env(WHATSAPP_CONNECTION_HELP_EMAIL: nil, SMTP_ADDRESS: 'smtp.exemplo.test') { expect(pedido.enviar!).to eq(:not_configured) }
    with_modified_env(WHATSAPP_CONNECTION_HELP_EMAIL: 'equipe@exemplo.test', SMTP_ADDRESS: nil) { expect(pedido.enviar!).to eq(:not_configured) }
    expect(ActionMailer::Base.deliveries).to be_empty
  end

  it 'o pedido da tela continua com quem pediu e a conta depois do envio' do
    em_outra_conta!
    Current.user = user
    Current.account = account

    with_modified_env(**configurado) { expect(pedido.enviar!).to eq(:sent) }

    expect([Current.user, Current.account]).to eq([user, account])
  ensure
    Current.reset
  end
end
