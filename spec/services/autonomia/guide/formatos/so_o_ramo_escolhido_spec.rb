require 'rails_helper'

# #4082 — a recusa da receita trazia o erro dos 31 tipos de passo; agora, só o do tipo que a pessoa montou.
RSpec.describe Autonomia::Guide::Formatos::SoORamoEscolhido do
  let(:esquema) { Autonomia::Automacao::Receita::ESQUEMA }
  let(:novo) { JsonSchemaDraft7.schema(described_class.de(esquema)) }

  def receita(*passos) = { 'gatilho' => { 'tipo' => 'conversa.criada' }, 'passos' => passos }

  def erros(*passos) = novo.validate(receita(*passos)).map { |erro| [erro['data_pointer'], erro['type']] }

  it 'aceita as receitas prontas, como o esquema de origem' do
    prontas = Autonomia::Automacao::Catalogo.todos['receitas'].pluck('receita')

    expect(prontas).to all(satisfy { |pronta| novo.valid?(pronta) && Autonomia::Automacao::Receita.esquema_valido?(pronta) })
  end

  it 'diz só o erro do passo escolhido', :aggregate_failures do
    expect(erros({ 'id' => 'a', 'tipo' => 'esperar' })).to eq([['/passos/0', 'required']])
    expect(erros({ 'id' => 'a', 'tipo' => 'criar_card' })).to eq([['/passos/0/tipo', 'enum']])
    expect(erros({ 'id' => 'a' })).to eq([['/passos/0', 'required']])
    expect(erros('oi')).to eq([['/passos/0', 'object']])
  end

  it 'não mexe no esquema sem um campo que separe os ramos' do
    condicao = esquema.dig('definitions', 'condicao')

    expect(described_class.de(condicao)).to eq(condicao)
  end
end
