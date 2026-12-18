require 'rails_helper'

# #1431 (PR 2b, #3536) — com a flag rag_corte_formatos, a planilha da base é lida pela posição das células
# (PlanilhaBlocos): cada aba é uma seção, a linha de uma célula só logo acima da tabela é o título dela, a tabela abre
# com o retrato (colunas e quantas linhas), cada fileira sai "Coluna: valor" e é também trecho de item que devolve o
# grupo, com o valor como a planilha o guarda: o número sem o ruído do ponto flutuante, a porcentagem com "%" e a data
# no formato daqui. O texto devolvido é o de antes.
# Arquivo .xlsx de verdade, montado em memória.
RSpec.describe Autonomia::Agents::Knowledge::Processors::Xlsx do
  let(:account) { create(:account) }
  let(:agente) { instance_double(Autonomia::Agents::Agent, instrucao_mantida?: false, config: {}) }
  let(:file) { anexo_de_teste(planilha) }
  let(:fonte) do
    Struct.new(:id, :reference, :source_type, :file, :account, :agent, :blocos, keyword_init: true)
          .new(reference: 'planos.xlsx', source_type: 'xlsx', file: file, account: account, agent: agente)
  end
  let(:planilha) do
    Axlsx::Package.new.tap do |pacote|
      estilos = pacote.workbook.styles
      porcentagem = estilos.add_style(num_fmt: 9)
      data = estilos.add_style(format_code: 'dd/mm/yyyy')
      pacote.workbook.add_worksheet(name: 'Preços 2026') do |aba|
        aba.add_row(['TABELA DE PLANOS'])
        aba.add_row(%w[Plano Mensalidade Reajuste Vigência])
        aba.add_row(['Ouro', 0.1 + 0.2, 0.15, Date.new(2026, 1, 31)], style: [nil, nil, porcentagem, data])
        aba.add_row(['Prata', 1500.0, 0.1, Date.new(2026, 2, 28)], style: [nil, nil, porcentagem, data])
      end
      pacote.workbook.add_worksheet(name: 'Vazia')
      pacote.workbook.add_worksheet(name: 'Rede') { |aba| aba.add_row(['Atendimento em todo o Brasil']) }
    end.to_stream.read
  end
  let(:texto_de_antes) do
    "## Preços 2026\nTABELA DE PLANOS\nPlano | Mensalidade | Reajuste | Vigência\nOuro | 0.30000000000000004 | 0.15 | 2026-01-31\n" \
      "Prata | 1500.0 | 0.1 | 2026-02-28\n## Rede\nAtendimento em todo o Brasil"
  end

  def ler
    texto = described_class.new(fonte).extract
    [texto, fonte.blocos]
  end

  context 'with the flag off' do
    it 'reads the text as before and gives no blocks' do
      expect(ler).to eq([texto_de_antes, nil])
    end
  end

  context 'with the flag on' do
    before { account.enable_features!('rag_corte_formatos') }

    it 'keeps the text as before' do
      expect(ler.first).to eq(texto_de_antes)
    end

    it 'makes each sheet a section and the line right above the table its title, leaving the empty sheet out' do
      titulos = ler.last.select { |bloco| bloco[:tipo] == :titulo }
      expect(titulos.map { |bloco| [bloco[:nivel], bloco[:texto]] }).to eq([[1, 'Preços 2026'], [2, 'TABELA DE PLANOS'], [1, 'Rede']])
    end

    it 'opens the table with its columns and how many rows it has, as a piece of its own' do
      retrato = ler.last.find { |bloco| bloco[:tipo] == :paragrafo }
      expect(retrato).to eq(tipo: :paragrafo, texto: 'Colunas: Plano, Mensalidade, Reajuste, Vigência (2 linhas)', linhas: [3, 4],
                            sozinho: true, sem_item: true)
    end

    it 'labels every value with its column, as the spreadsheet shows it' do
      tabela = ler.last.find { |bloco| bloco[:tipo] == :tabela }
      expect(tabela).to eq(
        tipo: :tabela, sozinho: true, linhas: [3, 4],
        texto: "Plano: Ouro | Mensalidade: 0.3 | Reajuste: 15% | Vigência: 31/01/2026\n" \
               'Plano: Prata | Mensalidade: 1500 | Reajuste: 10% | Vigência: 28/02/2026',
        itens: ['Plano: Ouro | Mensalidade: 0.3 | Reajuste: 15% | Vigência: 31/01/2026',
                'Plano: Prata | Mensalidade: 1500 | Reajuste: 10% | Vigência: 28/02/2026']
      )
    end

    it 'keeps a line alone on its sheet as text, with no pieces of item' do
      expect(ler.last.last).to eq(tipo: :paragrafo, texto: 'Atendimento em todo o Brasil', linhas: [1, 1], sem_item: true)
    end

    # #3998 — a grade com o vazio entre as células passou do teto (a célula em A e outra em XFD em cada linha): a planilha vai
    # pelo texto, como a que passa do orçamento dos blocos.
    it 'goes by the text, with no blocks, when the grid it would build passes the cap' do
      stub_const("#{described_class}::MAX_CELULAS", 5)

      expect(ler).to eq([texto_de_antes, nil])
    end

    # #3998 — o texto cortado no teto de caracteres: os blocos da planilha inteira passariam dele, e o corte vai pelo texto.
    it 'gives no blocks when the text was cut at the character cap' do
      stub_const('Autonomia::Agents::Knowledge::Processors::Base::MAX_CARACTERES', 60)

      expect(ler).to eq(["## Preços 2026\nTABELA DE PLANOS", nil])
    end

    it 'cuts each group of rows into one piece, and each row into a piece of item that brings the group back', :aggregate_failures do
      trechos = Autonomia::Agents::Knowledge::CortePorSecao.new(ler.last, documento: 'planos').trechos
      grupo = trechos.index { |trecho| trecho.dig(:metadata, :material_type) == 'secao' && trecho[:text].include?('Plano: Ouro') }
      expect(trechos[grupo][:text]).to include('Plano: Prata')
      expect(trechos[grupo][:metadata]).to include(linhas: [3, 4])
      itens = trechos.select { |trecho| trecho.dig(:metadata, :material_type) == 'item' }
      expect(itens.map { |item| item[:text].lines.last }).to eq(['Plano: Ouro | Mensalidade: 0.3 | Reajuste: 15% | Vigência: 31/01/2026',
                                                                 'Plano: Prata | Mensalidade: 1500 | Reajuste: 10% | Vigência: 28/02/2026'])
      expect(itens.map { |item| item.dig(:metadata, :trecho_da_secao) }).to eq([grupo, grupo])
    end

    context 'with two tables apart by an empty row' do
      let(:planilha) do
        Axlsx::Package.new.tap do |pacote|
          pacote.workbook.add_worksheet(name: 'Tabelas') do |aba|
            aba.add_row(%w[Plano Valor])
            aba.add_row(['Ouro', 90])
            aba.add_row([])
            aba.add_row(%w[Cidade Prazo])
            aba.add_row(['Centro', 3])
          end
        end.to_stream.read
      end

      it 'keeps each table under its own titles (the empty row is not in the file)' do
        fileiras = ler.last.select { |bloco| bloco[:tipo] == :tabela }.flat_map { |bloco| bloco[:itens] }
        expect(fileiras).to eq(['Plano: Ouro | Valor: 90', 'Cidade: Centro | Prazo: 3'])
      end
    end
  end
end
