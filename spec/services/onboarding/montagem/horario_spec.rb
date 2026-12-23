require 'rails_helper'

RSpec.describe Onboarding::Montagem::Horario do
  let(:dias) do
    (0..6).map { |dia| { 'dia' => dia, 'fechado' => dia.zero?, 'abre' => dia.zero? ? '' : '08:30', 'fecha' => dia == 6 ? '24:00' : '18:00' } }
  end

  it 'vai para a caixa e liga o horário dela' do
    inbox = create(:inbox)

    described_class.new('dias' => dias).na_caixa!(inbox)

    expect(inbox.reload.working_hours_enabled).to be(true)
    expect(inbox.working_hours.find_by(day_of_week: 0)).to be_closed_all_day
    expect(inbox.working_hours.find_by(day_of_week: 1)).to have_attributes(open_hour: 8, open_minutes: 30, close_hour: 18, close_minutes: 0)
    expect(inbox.working_hours.find_by(day_of_week: 6)).to have_attributes(close_hour: 23, close_minutes: 59)
  end

  it 'quem fecha de madrugada vale, e na caixa fica aberto até o fim do dia' do
    pizzaria = described_class.new('dias' => dias.map { |dia| dia.merge('fecha' => '01:00') })

    expect(pizzaria).to be_valido
    expect(pizzaria.para_a_caixa.last).to include('open_hour' => 8, 'close_hour' => 23, 'close_minutes' => 59)
  end

  it 'só vale com os sete dias e com hora que existe' do
    expect(described_class.new('dias' => dias)).to be_valido
    expect(described_class.new('dias' => dias.first(6))).not_to be_valido
    expect(described_class.new('dias' => dias.map { |dia| dia.merge('abre' => '8h') })).not_to be_valido
    expect(described_class.new(nil)).not_to be_valido
  end
end
