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

  # Decisão do Rodrigo (b): o especialista recebe a lista ligada. O manual dele manda cotar direto com os quatro do
  # mínimo; quando os quatro vêm na primeira mensagem, sem a lista a cotação sairia antes de a Lia perguntar.
  describe 'no turno do especialista de auto' do
    let(:especialista) { Autonomia::Agents::Specialist.find_by!(agent: lia, slug: 'cotacao_auto') }
    let(:manual) { Autonomia::Insurance::QuoteAgent::Builder.instrucao_do_especialista('especialista_auto.md') }

    it 'sem pergunta ligada, recebe o manual de sempre' do
      expect(especialista.instrucao_do_sistema).to eq(manual)
    end

    it 'com perguntas ligadas, não cota com os quatro do mínimo antes de elas serem perguntadas' do
      described_class.trocar!(lia, { 'auto' => %w[uso jovem_condutor] })

      texto = especialista.reload.instrucao_do_sistema
      expect(texto).to start_with(manual)
      anexo = texto.delete_prefix(manual)
      expect(anexo).to include('Mesmo que os quatro do mínimo já tenham vindo, antes de chamar',
                               'Se alguma ainda não foi perguntada, não cote neste turno',
                               'no que falta perguntar (§B)', 'em moto, só o que vale para moto',
                               'do item 14 da §6', 'Sem a placa ainda, peça o mínimo')
      # Sem crase nem travessão: o modelo copia o que lê (§B.1 do comum).
      expect(anexo).not_to include('`', '—', '–')
      expect(anexo).to include("1. Para que o carro é usado: particular, trabalho, aplicativo ou táxi.\n" \
                               '2. Se alguém com menos de 26 anos dirige o carro e, se dirige, a idade e o sexo dessa pessoa.')
    end

    # #3574: a Lia e o especialista combinam o momento. Quem consulta a placa é o especialista: ela manda o mínimo a
    # ele primeiro e pergunta quando ele pedir (ou quando a pessoa já disse o veículo); a pergunta de opções segue a §4.
    it 'a Lia manda o mínimo ao especialista primeiro, e não empilha escolhas' do
      described_class.trocar!(lia, { 'auto' => %w[uso garagem_casa] })

      instrucao = lia.reload.instrucao_do_sistema
      expect(instrucao).to include('mande ao especialista primeiro', 'Pergunte quando ele',
                                   'se a pessoa já disse qual é o veículo',
                                   'Sem a placa, peça só o mínimo e deixe estas para depois.',
                                   'segue a seção 4: uma escolha por mensagem')
      expect(instrucao).not_to include('Pergunte junto')
    end

    # #3574: a Lia de antes do #380 lê a instrução da coluna, sem a seção 15. O especialista não pode esperar
    # perguntas que ela nunca faria.
    it 'na Lia sem as escolhas guardadas, o especialista recebe o manual de sempre' do
      described_class.trocar!(lia, { 'auto' => %w[uso] })
      lia.update_columns(config: lia.reload.config.except(Autonomia::Insurance::QuoteAgent::Builder::ESCOLHAS_DA_CORRETORA)) # rubocop:disable Rails/SkipsModelValidations

      expect(especialista.reload.instrucao_do_sistema).to eq(manual)
    end

    it 'a Lia pula a que não vale quando a pessoa disse o veículo, ou quando o especialista diz' do
      described_class.trocar!(lia, { 'auto' => %w[uso] })

      expect(lia.reload.instrucao_do_sistema).to include(
        'Se a pessoa disse que o seguro é de moto ou de caminhão, ou se o especialista disser que uma delas não vale'
      )
    end
  end

  it 'confere tudo antes de gravar qualquer coisa' do
    expect { described_class.conferir_todas!({ 'auto' => %w[uso placa] }) }.to raise_error(described_class::PerguntaInvalida)
    expect(described_class.conferir_todas!({ 'auto' => %w[km_por_mes uso] })).to eq('auto' => %w[uso km_por_mes])
    expect(lia.reload.config).not_to have_key(described_class::CHAVE)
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
