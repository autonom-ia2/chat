require 'rails_helper'

RSpec.describe Onboarding::Montagem::HorarioNasCaixas do
  let(:account) { create(:account) }
  let(:caixa) { create(:inbox, account: account) }

  before { Onboarding::Montagem::Ficha.new(account).guardar_proposta('horario' => horario('07:00')) }

  def nas_caixas
    described_class.new(Account.find(account.id))
  end

  def horario(abre)
    { 'do_site' => true, 'dias' => (0..6).map { |dia| { 'dia' => dia, 'fechado' => dia.zero?, 'abre' => abre, 'fecha' => '18:00' } } }
  end

  def segunda(inbox = caixa)
    inbox.reload.working_hours.find_by(day_of_week: 1)
  end

  it 'o horário da empresa passa a valer na caixa que conectou, uma vez só', :aggregate_failures do
    nas_caixas.conectou(caixa.id)
    expect(caixa.reload.working_hours_enabled).to be(true)
    expect(segunda.open_hour).to eq(7)

    caixa.update!(working_hours_enabled: false)
    nas_caixas.conectou(caixa.id)
    expect(caixa.reload.working_hours_enabled).to be(false)
  end

  it 'acompanha a troca de empresa e a correção', :aggregate_failures do
    nas_caixas.conectou(caixa.id)
    Onboarding::Montagem::Ficha.new(account.reload).recusar_empresa

    nas_caixas.trocar(horario('10:00'))
    expect(segunda.open_hour).to eq(10)

    nas_caixas.trocar(horario('11:00'))
    expect(segunda.open_hour).to eq(11)
  end

  it 'o horário que a pessoa mudou na caixa fica com ela' do
    nas_caixas.conectou(caixa.id)
    segunda.update!(open_hour: 8)

    nas_caixas.trocar(horario('10:00'))
    expect(segunda.open_hour).to eq(8)
  end

  it 'a caixa que já tinha horário não muda, nem quando ele é igual ao da empresa', :aggregate_failures do
    outra = create(:inbox, account: account)
    [caixa, outra].each { |inbox| Onboarding::Montagem::Horario.new(horario('07:00')).na_caixa!(inbox) }
    nas_caixas.conectou(caixa.id)

    nas_caixas.trocar(horario('10:00'))
    expect(segunda.open_hour).to eq(7)
    expect(segunda(outra).open_hour).to eq(7)
  end

  it 'não mexe em caixa de outra conta' do
    de_fora = create(:inbox)

    nas_caixas.conectou(de_fora.id)
    expect(de_fora.reload.working_hours_enabled).to be(false)
  end
end
