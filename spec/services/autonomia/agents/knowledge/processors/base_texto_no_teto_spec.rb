require 'rails_helper'

# #3540 — o texto (txt, md, json, csv) para em Base::MAX_CARACTERES na última linha inteira, e o aviso ao dono diz até onde
# leu (o cartão "lido em parte", unidade `parte`). O teto é trocado no teste por um pequeno.
RSpec.describe Autonomia::Agents::Knowledge::Processors::Base do
  let(:account) { create(:account) }
  let(:agente) { instance_double(Autonomia::Agents::Agent, instrucao_mantida?: false, config: {}) }

  def ler(tipo, bytes)
    fonte = Struct.new(:id, :reference, :source_type, :file, :account, :agent, :blocos, :paginas_de_fora, keyword_init: true)
                  .new(reference: "material.#{tipo}", source_type: tipo, file: anexo_de_teste(bytes), account: account, agent: agente)
    [Autonomia::Agents::Knowledge::Processors::Dispatcher.for(fonte).extract, fonte]
  end

  before { stub_const("#{described_class}::MAX_CARACTERES", 40) }

  it 'stops the txt at the last whole line and tells where it stopped', :aggregate_failures do
    texto, fonte = ler('txt', "Plano Ouro custa 90\nPlano Prata custa 60\nPlano Bronze custa 30\n")

    expect(texto).to eq("Plano Ouro custa 90\nPlano Prata custa 60")
    expect(fonte.paginas_de_fora).to eq('unidade' => 'parte', 'ate' => 'Plano Prata custa 60')
  end

  it 'stops the json and the csv text too, without the blocks of the whole file', :aggregate_failures do
    json, fonte_json = ler('json', [{ plano: 'Ouro', valor: 90 }, { plano: 'Prata', valor: 60 }, { plano: 'Bronze', valor: 30 }].to_json)
    csv, fonte_csv = ler('csv', "Plano;Valor\nOuro;90\nPrata;60\nBronze;30\nCobre;10\nFerro;5\n")

    expect(json.length).to be <= 40
    expect(fonte_json.paginas_de_fora).to include('unidade' => 'parte')
    expect(fonte_json.blocos).to be_nil
    expect(csv.length).to be <= 40
    expect(fonte_csv.paginas_de_fora).to include('unidade' => 'parte')
  end

  it 'never comes back empty when the first line alone passes the cap' do
    texto, fonte = ler('txt', "\n#{'x' * 60}")

    expect([texto, fonte.paginas_de_fora['unidade']]).to eq(["\n#{'x' * 39}", 'parte'])
  end

  it 'logs without an id when the file is not a Source (the Guide attachment)' do
    anexo = Struct.new(:reference, :source_type, :file, :account, :agent, :paginas_de_fora, keyword_init: true)
                  .new(reference: 'guia.txt', source_type: 'txt', file: anexo_de_teste("#{'Linha longa ' * 5}\nfim"), account: account, agent: agente)

    expect(Autonomia::Agents::Knowledge::Processors::Text.new(anexo).extract.length).to be <= 40
  end

  it 'leaves the text that fits as before' do
    texto, fonte = ler('txt', "Plano Ouro custa 90\n")

    expect([texto, fonte.paginas_de_fora]).to eq(["Plano Ouro custa 90\n", nil])
  end
end
