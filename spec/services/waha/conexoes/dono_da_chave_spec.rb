require 'rails_helper'

# #3595 — a conexão do WhatsApp não depende da pessoa cuja chave ela usa: rebaixada, removida ou com chave nova, a conexão segue.
describe Waha::Conexoes::DonoDaChave do
  include_context 'with motor do whatsapp'

  let(:account) { create(:account) }
  let(:dona) { create(:user, account: account, role: :administrator) }
  let(:quem_mudou) { create(:user, account: account, role: :administrator) }
  let!(:mais_antigo) { create(:user, account: account, role: :administrator) }
  let!(:caixa) { caixa_waha(account, numero: '5511990000001') }
  let!(:outra) { caixa_waha(account, numero: '5511990000002') }
  let!(:de_outro) { caixa_waha(account, numero: '5511990000003') }
  let(:dono) { Waha::RichNative::Inbound::OWNER_KEY }

  before do
    [caixa, outra].each { |inbox| apontar(inbox, dona) }
    apontar(de_outro, mais_antigo)
  end

  def apontar(inbox, pessoa)
    canal = inbox.channel
    canal.update!(additional_attributes: canal.additional_attributes.merge(dono => pessoa.id))
    motor.apps["app_#{canal.additional_attributes['session']}"]['config']['accountToken'] = pessoa.access_token.token
  end

  def chave_no_motor(inbox)
    motor.apps[inbox.channel.additional_attributes['app_id']]['config']['accountToken']
  end

  def dono_no_painel(inbox)
    inbox.channel.reload.additional_attributes[dono]
  end

  def rebaixar!(pessoa)
    pessoa.account_users.find_by(account: account).update!(role: :agent)
  end

  describe '#passar!' do
    it 'passa as conexões da dona para quem fez a mudança, no motor e no painel, sem mexer no resto do conector' do
      rebaixar!(dona)
      described_class.new(account).passar!(de: dona.id, quem_pediu: quem_mudou.id)

      [caixa, outra].each do |inbox|
        expect(chave_no_motor(inbox)).to eq(quem_mudou.access_token.token)
        expect(dono_no_painel(inbox)).to eq(quem_mudou.id)
        expect(motor.apps[inbox.channel.additional_attributes['app_id']]['config']['outro']).to eq('fica' => true)
      end
      expect(chave_no_motor(de_outro)).to eq(mais_antigo.access_token.token)
      expect(dono_no_painel(de_outro)).to eq(mais_antigo.id)
    end

    it 'sem quem pediu, ou quando quem pediu não é administrador, passa para o administrador mais antigo' do
      agente = create(:user, account: account, role: :agent)
      rebaixar!(dona)

      described_class.new(account).passar!(de: dona.id, quem_pediu: agente.id)

      expect(chave_no_motor(caixa)).to eq(mais_antigo.access_token.token)
      expect(dono_no_painel(caixa)).to eq(mais_antigo.id)
    end

    it 'sem nenhum outro administrador, não mexe em nada' do
      [dona, mais_antigo].each { |pessoa| rebaixar!(pessoa) }

      described_class.new(account).passar!(de: dona.id)

      expect(chave_no_motor(caixa)).to eq(dona.access_token.token)
      expect(dono_no_painel(caixa)).to eq(dona.id)
    end

    it 'a dona continua administradora (o papel voltou antes do job rodar): nada muda' do
      described_class.new(account).passar!(de: dona.id, quem_pediu: quem_mudou.id)

      expect(chave_no_motor(caixa)).to eq(dona.access_token.token)
      expect(dono_no_painel(caixa)).to eq(dona.id)
      expect(motor.chamadas).not_to include(:update_app)
    end

    it 'o App registrado na caixa é conector de outra caixa: a chave não vai para ele' do
      motor.apps[caixa.channel.additional_attributes['app_id']]['config']['inboxIdentifier'] = 'outra-caixa'
      motor.apps[caixa.channel.additional_attributes['app_id']]['config']['inboxId'] = 0
      rebaixar!(dona)

      described_class.new(account).passar!(de: dona.id, quem_pediu: quem_mudou.id)

      expect(chave_no_motor(caixa)).to eq(dona.access_token.token)
      expect(dono_no_painel(caixa)).to eq(dona.id)
      expect(dono_no_painel(outra)).to eq(quem_mudou.id)
    end

    it 'motor que não grava: as outras caixas passam, a que falhou fica com a dona e a falha sobe para tentar de novo' do
      rebaixar!(dona)
      allow(motor).to receive(:update_app).and_wrap_original do |original, app_id, app|
        raise Waha::Client::Error.new('motor fora', status: 502) if app_id == caixa.channel.additional_attributes['app_id']

        original.call(app_id, app)
      end

      expect { described_class.new(account).passar!(de: dona.id, quem_pediu: quem_mudou.id) }.to raise_error(Waha::Client::Error)

      expect(dono_no_painel(caixa)).to eq(dona.id)
      expect(dono_no_painel(outra)).to eq(quem_mudou.id)
      expect(chave_no_motor(outra)).to eq(quem_mudou.access_token.token)
    end
  end

  describe '#renovar!' do
    it 'a dona gerou uma chave nova: as conexões dela passam a usar a nova e continuam dela' do
      dona.access_token.regenerate_token

      described_class.new(account).renovar!(dona.reload)

      [caixa, outra].each do |inbox|
        expect(chave_no_motor(inbox)).to eq(dona.access_token.token)
        expect(dono_no_painel(inbox)).to eq(dona.id)
      end
    end
  end

  describe '#renovar! de quem já não é administradora' do
    it 'em vez de renovar, passa as conexões para um administrador' do
      rebaixar!(dona)
      dona.access_token.regenerate_token

      described_class.new(account).renovar!(dona.reload)

      expect(dono_no_painel(caixa)).to eq(mais_antigo.id)
      expect(chave_no_motor(caixa)).to eq(mais_antigo.access_token.token)
    end
  end

  describe 'quando acontece' do
    it 'rebaixar a dona a agente pede a troca, com quem fez a mudança' do
      Current.user = quem_mudou
      acesso = dona.account_users.find_by(account: account)

      expect { acesso.update!(role: :agent) }
        .to have_enqueued_job(Waha::Conexoes::DonoDaChaveJob).with('passar', dona.id, account_id: account.id, quem_pediu_id: quem_mudou.id)
    ensure
      Current.reset
    end

    it 'rebaixar e mudar outra coisa do acesso na mesma transação (como o Enterprise faz com a função) ainda pede a troca' do
      acesso = dona.account_users.find_by(account: account)

      expect do
        AccountUser.transaction do
          acesso.update!(role: :agent)
          acesso.update!(availability: :busy)
        end
      end.to have_enqueued_job(Waha::Conexoes::DonoDaChaveJob).with('passar', dona.id, account_id: account.id, quem_pediu_id: nil)
    end

    it 'tirar a dona da conta pede a troca' do
      acesso = dona.account_users.find_by(account: account)

      expect { acesso.destroy! }
        .to have_enqueued_job(Waha::Conexoes::DonoDaChaveJob).with('passar', dona.id, account_id: account.id, quem_pediu_id: nil)
    end

    it 'mudar outra coisa do acesso não pede nada' do
      expect { dona.account_users.find_by(account: account).update!(availability: :busy) }
        .not_to have_enqueued_job(Waha::Conexoes::DonoDaChaveJob)
    end

    it 'gerar uma chave nova pede a renovação' do
      expect { dona.access_token.regenerate_token }
        .to have_enqueued_job(Waha::Conexoes::DonoDaChaveJob).with('renovar', dona.id)
    end

    it 'o job leva a troca até o fim' do
      perform_enqueued_jobs(only: Waha::Conexoes::DonoDaChaveJob) do
        Current.user = quem_mudou
        dona.account_users.find_by(account: account).update!(role: :agent)
      ensure
        Current.reset
      end

      expect(chave_no_motor(caixa)).to eq(quem_mudou.access_token.token)
      expect(dono_no_painel(caixa)).to eq(quem_mudou.id)
    end
  end
end
