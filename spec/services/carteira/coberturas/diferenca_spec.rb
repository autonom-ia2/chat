require 'rails_helper'

# #4066 — o que o PDF guardado num seguro diz de diferente do cadastro: qual aviso a corretora vê, e o que fica guardado dele.
# Nada aqui chama a IA: o resultado do leitor já vem pronto. Tudo fictício.
RSpec.describe Carteira::Coberturas::Diferenca do
  let(:account) { conta_com_carteira }
  let(:marina) { create(:contact, account: account, name: 'Marina Souza Exemplo') }
  let(:apolice) do
    criar_apolice(marina, numero: 'EX-000111', inicio_vigencia: Date.new(2025, 12, 16), fim_vigencia: Date.new(2026, 12, 16),
                          dono_documento: '12345678909')
  end
  let(:do_pdf) do
    { 'numero' => 'EX 000111', 'inicio_vigencia' => '2025-12-16', 'fim_vigencia' => '2026-12-16', 'seguradora' => 'Seguradora Exemplo',
      'segurado_nome' => 'MARINA SOUZA EXEMPLO', 'segurado_documento' => '123.456.789-09', 'tipo' => 'auto', 'bem' => 'Carro Exemplo',
      'valor_centavos' => 341_000 }
  end
  let(:da_renovacao) { { 'numero' => 'EX-000222', 'inicio_vigencia' => '2026-12-16', 'fim_vigencia' => '2027-12-16' } }

  def resultado(**campos)
    Carteira::Leitor::Resultado.lido(campos: do_pdf.merge(campos.stringify_keys), paginas_total: 2, paginas_enviadas: [1, 2])
  end

  def aviso(**)
    described_class.do_resultado(apolice, resultado(**))
  end

  def caso(**)
    aviso(**)&.fetch('caso')
  end

  it 'sem número nem data diferente, não há aviso: ponto, traço e espaço não contam' do
    expect(aviso).to be_nil
  end

  it 'o que o PDF não trouxe não é diferença, e o que falta no cadastro é' do
    expect(aviso(numero: nil, inicio_vigencia: nil)).to be_nil

    apolice.update!(inicio_vigencia: nil)
    expect(caso).to eq('igual')
  end

  it 'com número ou data diferente, guarda o que o PDF diz, sem o CPF nem o que só serve à apólice nova' do
    expect(aviso(numero: 'EX-000999')).to eq(
      'caso' => 'igual', 'numero' => 'EX-000999', 'inicio_vigencia' => '2025-12-16', 'fim_vigencia' => '2026-12-16',
      'segurado' => 'MARINA SOUZA EXEMPLO', 'mesmo_documento' => true
    )
  end

  it 'só diz que o documento é o mesmo quando ele está nos dois lados' do
    expect(aviso(numero: 'EX-000999', segurado_documento: nil)).not_to have_key('mesmo_documento')

    apolice.update!(dono_documento: nil)
    expect(aviso(numero: 'EX-000999')).not_to have_key('mesmo_documento')
  end

  describe 'o que não é apólice' do
    it 'só o leitor diz, e a proposta de renovação que ele recusou não vira renovação' do
      recusado = Carteira::Leitor::Resultado.recusado(Carteira::Leitor::Resultado::NAO_E_APOLICE, paginas_total: 1, paginas_enviadas: [1])

      expect(described_class.do_resultado(apolice, recusado)).to eq('caso' => 'nao_e_apolice')
    end

    it 'o que não deu para ler não gera aviso' do
      ilegivel = Carteira::Leitor::Resultado.recusado(Carteira::Leitor::Resultado::NAO_DEU, motivo: :sem_texto)

      expect(described_class.do_resultado(apolice, ilegivel)).to be_nil
    end
  end

  describe 'o PDF da renovação' do
    it 'leva também o que a apólice nova precisa' do
      expect(aviso(**da_renovacao)).to eq(
        'caso' => 'renovacao', **da_renovacao, 'segurado' => 'MARINA SOUZA EXEMPLO', 'tipo' => 'auto', 'seguradora' => 'Seguradora Exemplo',
        'valor_centavos' => 341_000, 'bem' => 'Carro Exemplo', 'mesmo_documento' => true
      )
    end

    it 'o valor lido sem certeza não vai' do
      lido = Carteira::Leitor::Resultado.lido(campos: do_pdf.except('valor_centavos').merge(da_renovacao), paginas_total: 2,
                                              paginas_enviadas: [1, 2], a_confirmar: { 'valor_centavos' => 341_000 })

      expect(described_class.do_resultado(apolice, lido)).not_to have_key('valor_centavos')
    end

    it 'começa até trinta dias antes ou depois do fim, e termina depois dele' do
      expect(%w[2026-11-16 2027-01-15].map { |comeca| caso(**da_renovacao, inicio_vigencia: comeca) }).to all(eq('renovacao'))
      expect(%w[2026-11-15 2027-01-16].map { |comeca| caso(**da_renovacao, inicio_vigencia: comeca) }).to all(eq('igual'))
      expect(caso(**da_renovacao, fim_vigencia: '2026-12-16')).to eq('igual')
    end
  end

  describe 'o segurado é outro' do
    it 'com CPF nos dois lados, decide o documento, mesmo com o nome escrito de outro jeito' do
      expect(caso(numero: 'EX-000999', segurado_nome: 'M. S. Exemplo')).to eq('igual')

      outro = aviso(segurado_documento: '100.200.300-88')
      expect(outro).to include('caso' => 'outro', 'outro_documento' => true)
      expect(outro).not_to have_key('mesmo_documento')
      expect(outro.to_json).not_to include('100.200.300-88', '10020030088', '12345678909')
    end

    it 'faltando um dos documentos, decide o nome, se o número ou uma data também difere: o abreviado, sozinho, não é outro' do
      expect(caso(numero: 'EX-000999', segurado_documento: nil, segurado_nome: 'Marína  souza exemplo')).to eq('igual')

      marina.update!(name: 'Marina S. Exemplo')
      expect(aviso(segurado_documento: nil)).to be_nil
      expect(aviso(segurado_documento: nil, numero: 'EX-000999')).to include('caso' => 'outro', 'segurado' => 'MARINA SOUZA EXEMPLO')
      expect(caso(segurado_documento: nil, fim_vigencia: '2026-12-20')).to eq('outro')
      expect(aviso(segurado_documento: nil, numero: 'EX-000999')).not_to have_key('outro_documento')
    end

    it 'sem documento nem nome para comparar, nunca: decidem as datas' do
      expect(caso(**da_renovacao, segurado_documento: nil, segurado_nome: nil)).to eq('renovacao')
    end

    it 'vem antes da renovação, e a confirmação de que o PDF é deste seguro segue para ela' do
      outro = aviso(**da_renovacao, segurado_documento: '100.200.300-88')

      expect(outro['caso']).to eq('outro')
      expect(described_class.sem_o_segurado(apolice, outro)).to eq(outro.merge('caso' => 'renovacao'))
    end

    it 'com a empresa no seguro, o nome é o dela', if: ChatwootApp.enterprise? do
      apolice.update!(company: create(:company, account: account, name: 'Oficina Exemplo'), dono_documento: nil)

      expect(caso(numero: 'EX-000999', segurado_documento: nil, segurado_nome: 'OFICINA EXEMPLO')).to eq('igual')
      expect(caso(numero: 'EX-000999', segurado_documento: nil)).to eq('outro')
    end
  end

  describe 'o número que já é de outro seguro' do
    before { criar_apolice(create(:contact, account: account), numero: 'EX-000222', fim_vigencia: Date.new(2027, 12, 16)) }

    it 'vem antes do segurado e da renovação' do
      expect(caso(**da_renovacao, segurado_documento: '100.200.300-88')).to eq('numero')
    end

    it 'com outro fim, ou em outra seguradora, não é o mesmo seguro' do
      expect(caso(**da_renovacao, fim_vigencia: '2027-12-20')).to eq('renovacao')

      Carteira::Apolice.find_by!(numero: 'EX-000222').update!(seguradora: 'Outra Exemplo', seguradora_chave: 'outraexemplo')
      expect(caso(**da_renovacao)).to eq('renovacao')
    end
  end

  describe 'como a tela lê' do
    it 'só o que mudou, com o cadastro e o PDF' do
      expect(described_class.na_tela(apolice, aviso(numero: 'EX-000999', fim_vigencia: '2026-12-20'))).to eq(
        caso: 'igual', segurado: 'MARINA SOUZA EXEMPLO', soODocumento: false,
        mudancas: [{ campo: 'numero', antes: 'EX-000111', noPdf: 'EX-000999' }, { campo: 'termina', antes: '2026-12-16', noPdf: '2026-12-20' }]
      )
    end

    it 'no segurado que é outro, os dois nomes; no que não é apólice, nada' do
      outro = aviso(segurado_documento: '100.200.300-88', segurado_nome: 'Caio Exemplo')

      expect(described_class.na_tela(apolice, outro)).to eq(
        caso: 'outro', segurado: 'Caio Exemplo', soODocumento: false,
        mudancas: [{ campo: 'segurado', antes: 'Marina Souza Exemplo', noPdf: 'Caio Exemplo' }]
      )
      expect(described_class.na_tela(apolice, { 'caso' => 'nao_e_apolice' })).to eq(
        caso: 'nao_e_apolice', segurado: nil, soODocumento: false, mudancas: []
      )
    end

    it 'com o mesmo nome, ou sem nome no PDF, diz que só o documento é outro, sem o número dele' do
      ['MARINA SOUZA EXEMPLO', nil].each do |nome|
        na_tela = described_class.na_tela(apolice, aviso(segurado_documento: '100.200.300-88', segurado_nome: nome))

        expect(na_tela).to eq(caso: 'outro', segurado: nome, soODocumento: true, mudancas: [])
        expect(na_tela.to_json).not_to include('100.200.300-88', '10020030088', '12345678909')
      end
    end
  end
end
