require 'rails_helper'

# #4085: quem escolhe o número escolhe com um toque, e só vê o que dá para escolher.
RSpec.describe Autonomia::Guide::CartaoDaCampanha::EscolhaDoNumero do
  def caixa(nome, telefone = nil)
    instance_double(Inbox, name: nome, channel: Struct.new(:phone_number).new(telefone))
  end

  def conserto(*caixas) = I18n.with_locale(:pt_BR) { described_class.new(caixas).conserto }
  def botoes(...) = conserto(...)[:opcoes]&.pluck(:rotulo)

  it 'até três, um botão para cada' do
    expect(botoes(caixa('Centro'), caixa('Norte'), caixa('Sul'))).to eq(%w[Centro Norte Sul])
  end

  it 'mais de três, o Guia mostra a lista', :aggregate_failures do
    muitos = conserto(*%w[A B C D].map { |nome| caixa(nome) })

    expect(muitos).to include(rotulo: 'Escolher o número', falta: 'Falta escolher de qual número a campanha sai.')
    expect(muitos).not_to include(:opcoes)
  end

  it 'nomes iguais ganham o final do número' do
    expect(botoes(caixa('Loja', '+5511900004321'), caixa('Loja', '+5511900008765'), caixa('Norte', '+5511900001111')))
      .to eq(['Loja, final 4321', 'Loja, final 8765', 'Norte'])
  end

  it 'iguais e sem número para distinguir, o Guia ajuda a escolher' do
    expect(botoes(caixa('Loja'), caixa('Loja'))).to be_nil
  end

  it 'nenhum: leva a conectar' do
    expect(conserto).to include(rotulo: 'Conectar um número')
  end
end
