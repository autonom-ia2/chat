require 'rails_helper'

# #1431 (PR 2b, #3536) — o CSV é material da base: o separador sai do número de colunas das linhas, o texto vem em
# UTF-8 mesmo do arquivo salvo no Windows, e com a flag rag_corte_formatos os blocos são os da planilha (PlanilhaBlocos):
# a primeira linha sem número é o cabeçalho, cada fileira sai "Coluna: valor", em grupos que viram um trecho cada.
RSpec.describe Autonomia::Agents::Knowledge::Processors::Csv do
  let(:account) { create(:account) }
  let(:agente) { instance_double(Autonomia::Agents::Agent, instrucao_mantida?: false, config: {}) }
  let(:bytes) { "Plano,Valor\nOuro,90\n" }
  let(:file) { double('attachment', attached?: true, download: bytes) } # rubocop:disable RSpec/VerifiedDoubles
  let(:fonte) do
    Struct.new(:id, :reference, :source_type, :file, :account, :agent, :blocos, keyword_init: true)
          .new(reference: 'precos.csv', source_type: 'csv', file: file, account: account, agent: agente)
  end

  def ler
    texto = described_class.new(fonte).extract
    [texto, fonte.blocos]
  end

  def fileiras(blocos)
    blocos.select { |bloco| bloco[:tipo] == :tabela }.flat_map { |bloco| bloco[:itens] }
  end

  it 'is the reader of the csv material' do
    expect(Autonomia::Agents::Knowledge::Processors::Dispatcher.for(fonte)).to be_a(described_class)
  end

  context 'with the flag off' do
    let(:bytes) { "Plano;Valor\nOuro;90,50\n" }

    it 'reads the text one line per line, with the cells apart, and gives no blocks', :aggregate_failures do
      expect(ler).to eq(["Plano | Valor\nOuro | 90,50", nil])
    end
  end

  context 'with the flag on' do
    before { account.enable_features!('rag_corte_formatos') }

    context 'with semicolons, the Excel in Portuguese' do
      let(:bytes) { "Serviço;Preço (R$);Prazo\nBanho;45,00;1 dia\nTosa;60,00;2 dias\n" }

      it 'labels every value with its column, keeping the decimal comma inside the cell' do
        expect(fileiras(ler.last)).to eq(['Serviço: Banho | Preço (R$): 45,00 | Prazo: 1 dia', 'Serviço: Tosa | Preço (R$): 60,00 | Prazo: 2 dias'])
      end

      it 'opens the table with what it has, as a piece of its own' do
        retrato = ler.last.first
        expect(retrato).to include(tipo: :paragrafo, texto: 'Colunas: Serviço, Preço (R$), Prazo (2 linhas)', sozinho: true, linhas: [2, 3])
      end
    end

    context 'with semicolons and a decimal comma in every row' do
      let(:bytes) { "Faixa;Valor\n0,5;1,5\n1,5;2,5\n2,5;3,5\n" }

      it 'splits by the semicolon, not by the comma inside the numbers' do
        expect(fileiras(ler.last)).to eq(['Faixa: 0,5 | Valor: 1,5', 'Faixa: 1,5 | Valor: 2,5', 'Faixa: 2,5 | Valor: 3,5'])
      end
    end

    context 'with tabs' do
      let(:bytes) { "Plano\tValor\nOuro\t90\n" }

      it 'finds the separator by the columns' do
        expect(fileiras(ler.last)).to eq(['Plano: Ouro | Valor: 90'])
      end
    end

    context 'with a file saved on Windows, with a byte order mark or in Windows-1252' do
      let(:bytes) { "\uFEFFPlano;Descrição\nOuro;Proteção total\n".encode('Windows-1252', fallback: { "\uFEFF" => '' }).b }

      it 'keeps the accents' do
        expect(fileiras(ler.last)).to eq(['Plano: Ouro | Descrição: Proteção total'])
      end
    end

    context 'with the byte order mark of UTF-8' do
      let(:bytes) { "\uFEFFPlano,Valor\nOuro,90\n".b }

      it 'does not take the mark as part of the first column' do
        expect(fileiras(ler.last)).to eq(['Plano: Ouro | Valor: 90'])
      end
    end

    context 'with an empty cell in the middle' do
      let(:bytes) { "Plano,Valor,Rede\nOuro,,nacional\n" }

      it 'leaves it out without moving the other columns' do
        expect(fileiras(ler.last)).to eq(['Plano: Ouro | Rede: nacional'])
      end
    end

    context 'with a first line that has a number' do
      let(:bytes) { "Ouro,90\nPrata,60\n" }

      it 'reads the lines as text, with no column titles' do
        expect(ler.last).to eq([{ tipo: :paragrafo, texto: "Ouro | 90\nPrata | 60", linhas: [1, 2], sem_item: true }])
      end
    end

    context 'with title lines above the table' do
      let(:bytes) { "CLINICA EXEMPLO\nTABELA DE PRECOS\n\nServico,Valor\nConsulta,180\n" }

      it 'makes the line right above the table its title, and the others text', :aggregate_failures do
        blocos = ler.last
        expect(blocos.first).to include(tipo: :paragrafo, texto: 'CLINICA EXEMPLO', linhas: [1, 1], sem_item: true)
        expect(blocos.second).to eq(tipo: :titulo, nivel: 2, texto: 'TABELA DE PRECOS')
        expect(fileiras(blocos)).to eq(['Servico: Consulta | Valor: 180'])
      end
    end

    context 'with a table that skips a line and goes on' do
      let(:bytes) { "Plano,Valor\nOuro,90\n\nPrata,60\n" }

      it 'keeps the titles of the columns after the blank line' do
        expect(fileiras(ler.last)).to eq(['Plano: Ouro | Valor: 90', 'Plano: Prata | Valor: 60'])
      end
    end

    context 'with a line in another shape after a table' do
      let(:bytes) { "Plano,Valor\nOuro,90\n\nObs,,Taxa,5\n" }

      it 'does not give it the titles of the table above' do
        expect(ler.last.last).to include(tipo: :paragrafo, texto: 'Obs | Taxa | 5')
      end
    end

    context 'with a line that holds only a number' do
      let(:bytes) { "Plano,Valor\nOuro,90\n0\nPrata,60\n" }

      it 'leaves it out: alone it says nothing' do
        expect(ler.last.pluck(:texto).join("\n")).not_to include("\n0\n")
      end
    end

    context 'with many lines' do
      let(:linhas) { (1..12).map { |n| "Plano #{n},#{n}0" } }
      let(:bytes) { (['Plano,Valor'] + linhas).join("\n") }

      it 'groups them, each group a piece of its own with the lines it covers', :aggregate_failures do
        grupos = ler.last.select { |bloco| bloco[:tipo] == :tabela }
        expect(grupos.map { |grupo| grupo[:itens].size }).to eq([5, 5, 2])
        expect(grupos.pluck(:linhas)).to eq([[2, 6], [7, 11], [12, 13]])
        expect(grupos.pluck(:sozinho)).to all(be(true))
      end
    end

    context 'with rows longer than a piece' do
      let(:bytes) { (['Plano,Descricao'] + (1..4).map { |n| "Plano #{n},#{'cobertura nacional ' * 30}" }).join("\n") }

      it 'closes the group before it passes the size of a piece' do
        grupos = ler.last.select { |bloco| bloco[:tipo] == :tabela }
        expect(grupos.map { |grupo| grupo[:texto].length }).to all(be <= Autonomia::Agents::Knowledge::Processors::PlanilhaBlocos::MAXIMO_DO_GRUPO)
      end
    end

    context 'with a semicolon inside the quotes of a comma file' do
      let(:bytes) { "Produto,Descricao,Valor\nA,\"um;dois\",10\nB,\"tres;quatro\",20\n" }

      it 'splits by the comma, that splits every line' do
        expect(fileiras(ler.last)).to eq(['Produto: A | Descricao: um;dois | Valor: 10', 'Produto: B | Descricao: tres;quatro | Valor: 20'])
      end
    end

    context 'with a single record' do
      let(:bytes) { "Ouro;90,50\n" }

      it 'splits it by the separator that gives more cells, keeping the decimal comma' do
        expect(ler.first).to eq('Ouro | 90,50')
      end
    end

    context 'with a row that is the start of a row of another group' do
      let(:bytes) { ['Produto;Valor', 'A;90', *(1..9).map { |n| "B#{n};#{n}" }, 'A;9', ''].join("\n") }

      it 'points the item of the row to the group that has the whole row' do
        trechos = Autonomia::Agents::Knowledge::CortePorSecao.new(ler.last, documento: 'produtos').trechos
        item = trechos.find { |trecho| trecho.dig(:metadata, :material_type) == 'item' && trecho[:text].end_with?('Produto: A | Valor: 9') }
        expect(trechos[item.dig(:metadata, :trecho_da_secao)][:text].lines.last).to eq('Produto: A | Valor: 9')
      end
    end

    context 'with a table of one row, like the label and value of a form' do
      let(:bytes) { "Codigo;Serviço;Unidade\nICO-012;Entrada provisória de energia;UD\n" }

      it 'gives it no picture of the table: the row says it all' do
        expect(ler.last).to eq([{ tipo: :tabela, texto: 'Codigo: ICO-012 | Serviço: Entrada provisória de energia | Unidade: UD',
                                  itens: ['Codigo: ICO-012 | Serviço: Entrada provisória de energia | Unidade: UD'],
                                  sozinho: true, linhas: [2, 2] }])
      end
    end

    context 'with more lines of text, with commas, than lines of table' do
      let(:bytes) do
        "Guia do plano\nO seguro cobre incêndio, roubo, danos elétricos e vendaval.\nA vigência é de 12 meses, com renovação automática.\n" \
          "Plano;Preço\nOuro;R$ 83,90\nPrata;R$ 47,30\n"
      end

      it 'splits by the separator that makes a table, not by the commas of the text' do
        expect(fileiras(ler.last)).to eq(['Plano: Ouro | Preço: R$ 83,90', 'Plano: Prata | Preço: R$ 47,30'])
      end
    end

    context 'with a cell over several lines of the file' do
      let(:bytes) { "Item;Obs;Preço\nBanho;\"um\ndois\ntres\";45,00\nTosa;curta;60,00\n" }

      it 'keeps the lines of the file, as the text editor shows them', :aggregate_failures do
        expect(fileiras(ler.last)).to eq(['Item: Banho | Obs: um dois tres | Preço: 45,00', 'Item: Tosa | Obs: curta | Preço: 60,00'])
        expect(ler.last.find { |bloco| bloco[:tipo] == :tabela }[:linhas]).to eq([2, 5])
      end
    end

    context 'with Windows and common line ends mixed' do
      let(:bytes) { "Plano;Valor\nOuro;90\r\nPrata;60\r\n" }

      it 'reads every line' do
        expect(fileiras(ler.last)).to eq(['Plano: Ouro | Valor: 90', 'Plano: Prata | Valor: 60'])
      end
    end

    context 'with numbers in the Brazilian way in the first line' do
      let(:bytes) { "Ouro;1.500,00\nPrata;R$ 2.500,00\n" }

      it 'does not take the first line as the titles of the columns' do
        expect(ler.last).to eq([{ tipo: :paragrafo, texto: "Ouro | 1.500,00\nPrata | R$ 2.500,00", linhas: [1, 2], sem_item: true }])
      end
    end

    context 'with a value alone in its column in the middle of the table' do
      let(:bytes) { "Plano;Valor\nOuro;90\n;Sob consulta\nPrata;60\n" }

      it 'keeps it in the table, under its column' do
        expect(fileiras(ler.last)).to eq(['Plano: Ouro | Valor: 90', 'Valor: Sob consulta', 'Plano: Prata | Valor: 60'])
      end
    end

    context 'with a title glued between two tables' do
      let(:bytes) { "Plano;Valor\nOuro;90\nServiços\nNome;Prazo\nBanho;3\nTosa;4\n" }

      it 'makes it the title of the table below', :aggregate_failures do
        expect(ler.last).to include(tipo: :titulo, nivel: 2, texto: 'Serviços')
        expect(fileiras(ler.last)).to eq(['Plano: Ouro | Valor: 90', 'Nome: Banho | Prazo: 3', 'Nome: Tosa | Prazo: 4'])
      end
    end

    context 'with a title above a table that has no titles of its own' do
      let(:bytes) { "Plano,Valor\nOuro,90\n\nEstoque\nOuro,5\nPrata,6\n" }

      it 'does not give it the titles of the table above' do
        expect(fileiras(ler.last)).to eq(['Plano: Ouro | Valor: 90'])
      end
    end

    context 'with a malformed file' do
      let(:bytes) { "Plano,Valor\n\"Ouro,90\nPrata\"x,60\n" }

      it 'still reads it, without stopping the material' do
        expect { ler }.not_to raise_error
      end
    end
  end
end
