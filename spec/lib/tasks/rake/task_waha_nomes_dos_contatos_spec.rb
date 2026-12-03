require 'rake'
require 'rails_helper'

RSpec.describe Rake::Task do
  subject(:task) { described_class['waha:nomes_dos_contatos'] }

  let(:account) { create(:account) }
  let(:nomes) do
    instance_double(Waha::NomesAntigos, pendentes: Contact.none, trocados: Contact.none).tap do |dublo|
      linha = Waha::NomesAntigos::Linha
      allow(dublo).to receive(:corrigir) { |&relatar| [linha.new(7, :trocar, :perfil), linha.new(8, :trocar, :perfil)].each(&relatar) }
      allow(dublo).to receive(:desfazer) { |&relatar| [linha.new(7, :devolver, :nome_anterior)].each(&relatar) }
    end
  end

  around do |exemplo|
    nivel = Rails.logger.level
    argumentos = ActiveJob::Base.log_arguments
    exemplo.run
  ensure
    Rails.logger.level = nivel
    ActiveJob::Base.log_arguments = argumentos
  end

  before do
    task.reenable
    allow(Waha::NomesAntigos).to receive(:new).and_return(nomes)
  end

  def rodar(**env)
    with_modified_env({ ACCOUNT_ID: account.id.to_s, APPLY: nil, DESFAZER: nil, LOTE: nil, PAUSA: nil }.merge(env)) { task.invoke }
  end

  it 'é prévia por padrão e mostra só ids e motivos' do
    expect { rodar }.to output(a_string_including('PRÉVIA', 'contact=7 trocar (perfil)', 'trocar:perfil=2', 'nada foi gravado')).to_stdout
    expect(Waha::NomesAntigos).to have_received(:new).with(account: account, gravar: false, lote: 50, pausa: 2.0)
  end

  it 'grava só com APPLY=1, no lote pedido' do
    expect { rodar(APPLY: '1', LOTE: '10', PAUSA: '5') }.to output(a_string_including('GRAVANDO')).to_stdout
    expect(Waha::NomesAntigos).to have_received(:new).with(account: account, gravar: true, lote: 10, pausa: 5.0)
  end

  it 'desfaz com DESFAZER=1' do
    expect { rodar(DESFAZER: '1') }.to output(a_string_including('devolver (nome_anterior)')).to_stdout
    expect(nomes).not_to have_received(:corrigir)
  end

  it 'exige a conta' do
    expect { rodar(ACCOUNT_ID: nil) }.to raise_error(KeyError)
  end
end
