require 'rails_helper'

# #4082 — a receita da Automação livre numa consulta só, tirada do esquema e do catálogo do editor.
RSpec.describe Autonomia::Guide::Formatos::ReceitaInteira do
  let(:esquema) { Autonomia::Automacao::Receita::ESQUEMA }
  let(:catalogo) { Autonomia::Automacao::Catalogo.todos }
  let(:texto) { described_class.new(esquema, catalogo).texto }

  def tipos_de_passo = esquema.dig('definitions', 'passo', 'oneOf').map { |passo| passo.dig('properties', 'tipo', 'const') }

  it 'o que está escolhido à mão existe no esquema e no catálogo', :aggregate_failures do
    expect(described_class::COMUNS - tipos_de_passo).to be_empty
    expect(described_class::PARTES_RARAS - esquema['definitions'].keys).to be_empty
    expect(described_class::CHAVES_RARAS - esquema.dig('properties', 'gatilho', 'properties').keys).to be_empty
    expect([described_class::EXEMPLO] - catalogo['receitas'].pluck('chave')).to be_empty
    expect(described_class::ACOES_RARAS - catalogo['passos'].pluck('acao')).to be_empty
    expect(described_class::ALVOS.keys).to match_array(catalogo['alvos'].keys)
  end

  it 'cita todo gatilho, todo passo e todo valor', :aggregate_failures do
    gatilhos = esquema.dig('properties', 'gatilho', 'properties', 'tipo', 'enum')
    campos = catalogo['valores'].map { |valor| valor['caminho'].split('.', 2).last }

    expect([*gatilhos.map { |nome| nome.split('.', 2).last }, *tipos_de_passo, *campos].reject { |nome| texto.include?(nome) }).to be_empty
  end

  it 'diz o que cada gatilho exige e a forma de cada parte citada', :aggregate_failures do
    expect(texto).to include('parado (etapa_id*, dias*)', '- duracao: {valor*: inteiro, unidade*: minutos|horas|dias}')
    expect(texto).to include('- acao {acao*: string, descricao*: string, caminho: {...}, corpo: {...}}')
    expect(texto).to include('dia_da_semana: inteiro 0-6', '0 = domingo', 'mensagem.criada: chegou ou saiu uma mensagem', 'data: AAAA-MM-DD')
    expect(texto).to include('semanal exige dia_da_semana; mensal exige dia_do_mes; uma_vez exige data')
    expect(texto).to include('status (open|resolved|pending|snoozed)', 'notes {content*}', 'o de contato lê contato.')
  end

  it 'diz o que a conferência cobra dos passos de IA', :aggregate_failures do
    expect(texto).to include('- caminhos: [2 a 8 itens: {nome*: string', '- leituras: [mensagens_recentes|')
    expect(texto).to include('destino do extrair: contato.nome|empresa.nome|contato.atributos.<chave>|', '|card.atributos.<chave>')
    expect(texto).to include('ia.<id>', 'criado.<id>')
  end

  it 'diz onde cada valor vale, como a Receita confere', :aggregate_failures do
    expect(texto).to include('- só nos filtros do gatilho mensagem.criada, nunca nos passos: mensagem.{tipo')
    expect(texto).to include('- só na condição do esperar_ate do gatilho card.entrou_na_etapa: card.{entrou_de_novo (bool)}')
    expect(texto).to include('- só nos gatilhos do mesmo assunto, e nos passos, não nos filtros: falhou.{texto}')
  end
end
