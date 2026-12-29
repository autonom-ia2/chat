require 'rails_helper'

# #4085: o Guia passou a fazer tudo o que a pessoa pode; os apps conectados (MCP) continuam com os limites de antes. Os dois
# usam o mesmo motor, então soltar uma ação para o Guia pode soltá-la também para o app, sem ninguém ver. Aqui isso falha.
RSpec.describe Mcp::Plataforma::Acoes do
  subject(:limites) { LimitesDosApps.new(account: account, user: create(:user, account: account, role: :administrator)) }

  let(:account) { create(:account) }
  let(:pedidos) { [] }

  # No lugar da plataforma: anota o pedido que sairia, sem fazer nada.
  before do
    porta = instance_double(Autonomia::Guide::ChamadaInterna)
    allow(porta).to receive(:chamar) do |verbo, caminho, **|
      pedidos << [verbo.to_s.upcase, caminho]
      Autonomia::Guide::ChamadaInterna::Resposta.new(codigo: '200', corpo: '{}')
    end
    allow(Autonomia::Guide::ChamadaInterna).to receive(:new).and_return(porta)
  end

  it 'o app não faz, não lê nem dispensa o sim em nada que hoje não alcança' do
    expect(limites.ganhou).to eq({})
  end

  it 'pedido direto às ferramentas do app, nada disso sai' do
    expect(limites.saiu(pedidos)).to eq([])
  end

  it 'tudo o que só o Guia alcança está no retrato dos limites (spec/fixtures/files/limites_dos_apps.yml)' do
    expect(limites.fora_do_retrato).to eq({})
  end

  it 'cada linha do retrato ainda é uma rota da plataforma' do
    expect(limites.sem_rota).to eq([])
  end

  # Sem isto, um retrato vazio ou uma comparação errada passaria calada.
  describe 'com a separação quebrada de propósito' do
    it 'acusa o app que faz o que só o Guia faz', :aggregate_failures do
      allow(described_class).to receive(:fora_do_catalogo?) { |acao| Autonomia::Guide::Acoes.fora_do_catalogo?(acao) }

      expect(limites.ganhou[:faz]).to include('DELETE contacts/:id', 'POST waha_calls/:id/terminate')
      expect(limites.saiu(pedidos)).to include('POST waha_calls/:id/terminate')
    end

    it 'acusa o app que lê o que só o Guia lê', :aggregate_failures do
      allow(described_class).to receive(:fora_da_leitura?) { |recurso| Autonomia::Guide::Acoes.fora_da_leitura?(recurso) }

      expect(limites.ganhou[:le]).to include('v2/reports/agents')
      expect(limites.saiu(pedidos)).to include('GET v2/reports/agents')
    end

    it 'acusa o app que deixou de pedir o sim' do
      allow(described_class).to receive(:new).and_wrap_original do |original, **argumentos|
        original.call(**argumentos).tap { |app| allow(app).to receive(:desfazivel?).and_return(true) }
      end

      expect(limites.ganhou[:sem_o_sim]).to eq(LimitesDosApps::RETRATO['so_com_o_sim'])
    end
  end
end
