require 'rails_helper'

# #4085: a tarefa longa só diz que não há registro quando leu a lista e ela veio vazia.
RSpec.describe Autonomia::Guide::Tarefas::Alvos do
  let(:receita) { Autonomia::Guide::Tarefas::Receita.new('acao' => 'PATCH contacts/:id', 'alvo' => { 'recurso' => 'contacts' }) }

  def listar(resposta)
    consulta = instance_double(Autonomia::Guide::Consulta, catalogo: ['contacts', 'contacts/:id'], json: resposta)
    described_class.new(consulta: consulta, receita: receita).listar
  end

  it 'lista vazia é nenhum registro' do
    expect(listar({ 'payload' => [] })).to eq([])
  end

  it 'resposta que não é lista não vira "nenhum registro"' do
    expect { listar({ 'message' => 'x' }) }.to raise_error(Autonomia::Guide::Tarefas::Recusada, /não consegui ler a lista/)
  end
end
