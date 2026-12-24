require 'rails_helper'

# #4144 — o que cada cliente ainda não tem com a corretora. Tudo fictício.
RSpec.describe Carteira::Oportunidades do
  let(:account) { conta_com_carteira }
  let(:hoje) { Carteira::Selo.hoje(account) }

  # Uma pessoa com estes seguros: { tipo => campos }. Sem campos, o seguro termina daqui a 90 dias.
  def cliente(nome, seguros, conta: account)
    create(:contact, :with_email, account: conta, name: nome, contact_type: :customer).tap do |pessoa|
      seguros.each { |tipo, campos| criar_apolice(pessoa, tipo: tipo.to_s, fim_vigencia: hoje + 90, **campos) }
    end
  end

  def do_grupo(id)
    account.contacts.where(ActiveRecord::Base.sanitize_sql_array([described_class::GRUPOS.fetch(id), described_class.cortes(account)])).pluck(:name)
  end

  def numeros
    described_class.new(account).call.to_h { |oportunidade| oportunidade.values_at(:id, :pessoas) }
  end

  it 'conta só quem tem um seguro com a corretora e não tem o outro' do
    cliente('Só auto', auto: {})
    cliente('Auto e residencial', auto: {}, residencial: {})
    cliente('Só residencial', residencial: {})
    cliente('Tem os três', auto: {}, residencial: {}, vida: {})
    cliente('Sem seguro', {})

    expect(numeros).to eq('auto_sem_residencial' => 1, 'residencial_sem_auto' => 1, 'auto_e_residencial_sem_vida' => 1)
    expect(do_grupo('auto_sem_residencial')).to eq(['Só auto'])
    expect(do_grupo('residencial_sem_auto')).to eq(['Só residencial'])
    expect(do_grupo('auto_e_residencial_sem_vida')).to eq(['Auto e residencial'])
  end

  it 'o vencido e o cancelado não contam como tem' do
    cliente('Residencial vencido', auto: {}, residencial: { fim_vigencia: hoje - 1 })
    cliente('Residencial cancelado', auto: {}, residencial: { cancelado_em: Time.current })
    cliente('Auto vencido', auto: { fim_vigencia: hoje - 1 })
    cliente('Residencial termina hoje', auto: {}, residencial: { fim_vigencia: hoje })

    expect(do_grupo('auto_sem_residencial')).to contain_exactly('Residencial vencido', 'Residencial cancelado')
  end

  it 'o renovado sem a apólice nova ainda conta, por até um ano; com a apólice nova, vale a nova' do
    cliente('Renovou o residencial', auto: {}, residencial: { fim_vigencia: hoje - 40, renovado_em: Time.current })
    cliente('Renovou há muito tempo', auto: {}, residencial: { fim_vigencia: hoje - 400, renovado_em: 1.year.ago })
    com_a_nova = cliente('A nova foi cancelada', auto: {}, residencial: { fim_vigencia: hoje - 40, renovado_em: Time.current })
    criar_apolice(com_a_nova, tipo: 'residencial', fim_vigencia: hoje + 300, cancelado_em: Time.current,
                              apolice_anterior: Carteira::Apolice.find_by!(contact_id: com_a_nova.id, tipo: 'residencial'))

    expect(do_grupo('auto_sem_residencial')).to contain_exactly('Renovou há muito tempo', 'A nova foi cancelada')
  end

  it 'o seguro de outra corretora conta como "tem fora": não oferece o que a pessoa já tem' do
    cliente('Residencial de fora', auto: {}, residencial: { de_fora: true })
    cliente('Auto de fora', auto: { de_fora: true })

    expect(numeros).to eq({})
  end

  it 'não mistura as contas' do
    cliente('De outra conta', { auto: {} }, conta: conta_com_carteira)

    expect(numeros).to eq({})
    expect(do_grupo('auto_sem_residencial')).to be_empty
  end

  it 'lê os seguros da conta uma vez só, com quantas oportunidades houver' do
    cliente('Só auto', auto: {})
    account.reload

    expect(consultas_da_carteira { described_class.new(account).call }).to eq(1)
  end
end
