require 'rails_helper'

# #3504 PR 4 — o que a Lia pergunta: a corretora liga perguntas do catálogo (só o que o formulário do AGGER aceita), a
# instrução da Lia ganha a seção delas, e as fixas (o mínimo) ficam com o especialista.
RSpec.describe Autonomia::Insurance::QuoteAgent::Perguntas do
  let(:account) { create(:account) }
  let(:lia) do
    Autonomia::Insurance::QuoteAgent::Builder.new(account: account, nome_agente: 'Clara', nome_corretora: 'Seguros do Vale').call
  end

  def da_tela(ramo = 'auto') = described_class.para_a_tela(lia.reload)[ramo]

  it 'começa só com o mínimo: as fixas ligadas, as demais desligadas, e a instrução de sempre' do
    fixas = da_tela.select { |item| item['fixa'] }

    expect(fixas.pluck('id')).to eq(%w[novo_ou_renovacao placa cep cpf])
    expect(fixas.pluck('tirada')).to all(be(false))
    expect(da_tela.reject { |item| item['fixa'] }.pluck('tirada')).to all(be(true))
    expect(lia.instrucao_do_sistema).not_to include('O que a corretora pede para você perguntar')
  end

  it 'liga as escolhidas, na ordem do catálogo, e a Lia passa a perguntá-las' do
    described_class.trocar!(lia, { 'auto' => %w[km_por_mes uso] })

    expect(described_class.ligadas(lia.reload, 'auto')).to eq(%w[uso km_por_mes])
    expect(da_tela.find { |item| item['id'] == 'uso' }['tirada']).to be(false)
    instrucao = lia.instrucao_do_sistema
    expect(instrucao).to include('## 15. O que a corretora pede para você perguntar')
    expect(instrucao).to include("1. Para que o carro é usado: particular, trabalho, aplicativo ou táxi.\n" \
                                 '2. Quantos quilômetros o carro roda por mês, mais ou menos.')
  end

  it 'desliga tudo com a lista vazia, e a instrução volta a ser a de sempre' do
    described_class.trocar!(lia, { 'auto' => %w[uso] })
    described_class.trocar!(lia, { 'auto' => [] })

    expect(described_class.ligadas(lia.reload, 'auto')).to eq([])
    expect(lia.instrucao_do_sistema).not_to include('## 15.')
  end

  it 'recusa a fixa, o id desconhecido, o ramo sem catálogo e o formato errado, sem gravar' do
    [{ 'auto' => %w[placa] }, { 'auto' => %w[cor_do_carro] }, { 'vida' => [] }, { 'auto' => 'uso' }, 'uso'].each do |corpo|
      expect { described_class.trocar!(lia, corpo) }
        .to raise_error(described_class::PerguntaInvalida) { |erro| expect(erro.campo).to eq('perguntas') }
    end
    expect(lia.reload.config).not_to have_key(described_class::CHAVE)
  end

  it 'não apaga as perguntas quando a corretora troca os dados dela' do
    described_class.trocar!(lia, { 'auto' => %w[uso] })
    Autonomia::Insurance::QuoteAgent::DadosDaCorretora.new(agent: lia.reload, nome_corretora: 'Vale Seguros').call

    expect(described_class.ligadas(lia.reload, 'auto')).to eq(%w[uso])
  end

  it 'ignora o id que saiu do catálogo, sem quebrar o turno' do
    lia.update!(config: lia.config.merge(described_class::CHAVE => { 'auto' => %w[uso antigo] }))

    expect(described_class.ligadas(lia.reload, 'auto')).to eq(%w[uso])
  end

  it 'tem o texto que a Lia lê em toda ligável, e nenhum marcador da instrução dentro' do
    described_class::CATALOGO.each do |ramo, itens|
      itens.reject { |item| item[:fixa] }.each do |item|
        expect(item[:pergunte]).to be_present, "#{ramo}/#{item[:id]} sem texto"
        expect(Autonomia::Insurance::QuoteAgent::Escolhas.marcador_dentro?(item[:pergunte])).to be(false)
      end
    end
  end
end
