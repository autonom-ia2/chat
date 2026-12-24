require 'rails_helper'

# #4082 — a árvore não pode perder, inventar nem trocar leitura: desmontada, ela devolve a lista de onde saiu.
RSpec.describe Autonomia::Guide::CatalogoEmArvore do
  # 'a/(b, c/(d, e))' => ['a/b', 'a/c/d', 'a/c/e']
  def desmontar(arvore) = arvore.lines(chomp: true).flat_map { |linha| nomes(linha) }

  def nomes(galho)
    comeco, dentro = galho.split('(', 2)
    return [galho] if dentro.nil?

    irmaos(dentro.delete_suffix(')')).flat_map { |filho| nomes(filho) }.map { |nome| "#{comeco}#{nome}" }
  end

  # Separa nas vírgulas de fora: as de dentro de um parêntese são de um filho.
  def irmaos(texto)
    texto.split(', ').each_with_object([]) do |pedaco, lista|
      aberto = lista.any? && lista.last.count('(') > lista.last.count(')')
      aberto ? lista[-1] = "#{lista.last}, #{pedaco}" : lista << pedaco
    end
  end

  # %w[a b c] => ['a', 'a/b']
  def comecos(partes) = (1...partes.size).map { |ate| partes.first(ate).join('/') }

  let(:catalogo) do
    conta = create(:account)
    Autonomia::Guide::Consulta.new(account: conta, user: create(:user, account: conta, role: :administrator)).catalogo
  end

  it 'o que é leitura e também tem filhos aparece sozinho; o que é só caminho, nunca' do
    lista = %w[contacts contacts/:id contacts/:id/notes contacts/search crm/cards crm/pipelines/:id labels reports/a/b]

    expect(described_class.montar(lista)).to eq(<<~ARVORE.strip)
      contacts
      contacts/(:id, :id/notes, search)
      crm/(cards, pipelines/:id)
      labels
      reports/a/b
    ARVORE
  end

  it 'desmontada, devolve o catálogo inteiro, sem perder nem trocar nenhuma leitura', :aggregate_failures do
    arvore = described_class.montar(catalogo)
    pais = catalogo.select { |leitura| catalogo.any? { |outra| outra.start_with?("#{leitura}/") } }
    caminhos = catalogo.flat_map { |leitura| comecos(leitura.split('/')) }

    expect(catalogo.size).to be > 250
    expect(desmontar(arvore).tally).to eq(catalogo.tally)
    expect(pais).to include('contacts')
    expect(pais - desmontar(arvore)).to eq([])
    expect((caminhos.uniq - catalogo) & desmontar(arvore)).to eq([])
    expect(arvore.length).to be < catalogo.join(', ').length * 0.6
  end
end
