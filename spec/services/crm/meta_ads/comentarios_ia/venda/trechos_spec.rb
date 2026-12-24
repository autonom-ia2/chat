require 'rails_helper'

# #4010: preço e link saem na conversa iguais ao texto da dona.
RSpec.describe Crm::MetaAds::ComentariosIa::Venda::Trechos do
  let(:account) { create(:account) }
  let(:curso) { cuidado('Curso por R$ 97 (casalume.example/curso). São 3 aulas.', 'price' => 'R$ 97', 'link' => 'casalume.example/curso') }
  let(:mentoria) { cuidado('Mentoria por R$ 497 em casalume.example/mentoria', 'price' => 'R$ 497', 'link' => 'casalume.example/mentoria') }

  def cuidado(texto, trechos)
    create(:crm_meta_ads_comment_care, account: account, sells_text: texto, selling_since: 1.day.ago,
                                       sells_excerpts: trechos.map { |kind, trecho| { 'kind' => kind, 'text' => trecho } })
  end

  def publicar(*partes, cares: [curso, mentoria], **de_onde)
    described_class.new(cares).publicar(partes.map { |care, texto| { produto: care&.id, texto: texto } }, **de_onde)
  end

  describe '#marcado' do
    it 'põe a marca no lugar do preço e do link, e deixa o resto igual' do
      expect(described_class.new(curso).marcado(curso)).to eq("Curso por [#{curso.id}.preco.1] ([#{curso.id}.link.1]). São 3 aulas.")
    end

    it 'o link que não abre não vai ao modelo, nem quando começa como um que abre' do
      care = cuidado('Curso por R$ 97 em casalume.example/velho ou casalume.example', 'price' => 'R$ 97', 'link' => 'casalume.example',
                                                                                      'broken_link' => 'casalume.example/velho')

      expect(described_class.new(care).marcado(care)).to eq("Curso por [#{care.id}.preco.1] em  ou [#{care.id}.link.1]")
    end

    it 'faltou o espaço depois do ponto: nenhuma palavra some' do
      care = cuidado('Curso online.Mentoria inclusa por R$ 97', 'price' => 'R$ 97')

      expect(described_class.new(care).marcado(care)).to eq("Curso online.Mentoria inclusa por [#{care.id}.preco.1]")
    end

    it 'um preço dentro de outro não se confunde' do
      care = create(:crm_meta_ads_comment_care, account: account, sells_text: 'De R$ 497 por R$ 49', selling_since: 1.day.ago,
                                                sells_excerpts: ['R$ 49', 'R$ 497'].map { |texto| { 'kind' => 'price', 'text' => texto } })

      expect(described_class.new(care).marcado(care)).to eq("De [#{care.id}.preco.2] por [#{care.id}.preco.1]")
    end
  end

  describe '#publicar' do
    it 'a marca vira o trecho igual ao da dona, cada produto com o seu' do
      resultado = publicar([curso, "O curso sai por [#{curso.id}.preco.1]: [#{curso.id}.link.1]"],
                           [mentoria, "A mentoria, [#{mentoria.id}.preco.1]."])

      expect(resultado).to have_attributes(texto: "O curso sai por R$ 97: casalume.example/curso\n\nA mentoria, R$ 497.", motivo: nil)
    end

    it 'marca de outro produto, inventada, quebrada ou sem colchete nunca sai', :aggregate_failures do
      ["[#{mentoria.id}.preco.1]", "[#{curso.id}.preco.9]", "[#{curso.id}.preco", "#{curso.id}.preco.1"].each do |marca|
        expect(publicar([curso, "Sai por #{marca}"])).to have_attributes(texto: nil, motivo: 'marca')
      end
      expect(publicar([nil, "Sai por [#{curso.id}.preco.1]"])).to have_attributes(texto: nil, motivo: 'marca')
    end

    it 'o preço de um na parte do outro é barrado, mesmo já dito na conversa' do
      expect(publicar([mentoria, 'A mentoria sai por R$ 97'], conversa: ['O curso é R$ 97'])).to have_attributes(texto: nil, motivo: 'outro_produto')
    end

    it 'o preço do outro é barrado mesmo quando a IA não leu os trechos dele' do
      sem_trechos = cuidado('Curso por R$ 97', {})

      expect(publicar([mentoria, 'Sai por R$ 97'], cares: [sem_trechos, mentoria], conversa: ['O curso é R$ 97']).motivo).to eq('outro_produto')
    end

    it 'quantidade não autoriza valor, e o valor que a pessoa propôs também não', :aggregate_failures do
      expect(publicar([curso, 'O curso custa R$ 3']).motivo).to eq('sem_fonte')
      ['Fechado, R$ 50', 'Fechado, 50 reais', 'Dou 50% de desconto', 'Faço em 50x'].each do |fala|
        expect(publicar([curso, fala], conversa: ['faz por R$ 50? ou 50 reais, 50% ou 50x']).motivo).to eq('sem_fonte')
      end
      expect(publicar([curso, 'Para 4 pessoas, certo?'], conversa: ['somos 4']).texto).to eq('Para 4 pessoas, certo?')
    end

    it 'o preço e o link de antes, já ditos na conversa, não saem mais; o link quebrado, nem das fontes', :aggregate_failures do
      antes = ['O curso sai por R$ 80 em casalume.example/antigo']
      expect(publicar([curso, 'Sai por R$ 80'], conversa: antes).motivo).to eq('sem_fonte')
      expect(publicar([curso, 'Veja casalume.example/antigo'], conversa: antes).motivo).to eq('sem_fonte')
      canal = 'https://video.example/@antigo'
      expect(publicar([curso, "Veja #{canal}"], conversa: [canal]).motivo).to eq('sem_fonte')
      expect(publicar([curso, 'Anotei: ana@casalume.example'], conversa: ['ana@casalume.example']).texto).to be_present

      quebrado = cuidado('Aula em casalume.example/velho', 'broken_link' => 'casalume.example/velho')
      resultado = publicar([quebrado, 'Veja casalume.example/velho'], cares: [quebrado], fontes: ['Site: casalume.example/velho'])
      expect(resultado.motivo).to eq('sem_fonte')
    end

    it 'o link colado a um rótulo é o mesmo link' do
      expect(publicar([curso, "Link:[#{curso.id}.link.1]"]).texto).to eq('Link:casalume.example/curso')
    end

    it 'outra moeda ou outra grandeza não é o mesmo preço', :aggregate_failures do
      ['Custa € 97', 'Custa US$ 97', 'Custa $97', 'Custa R$ 97 mil', 'Custa R$ 97k'].each do |fala|
        expect(publicar([curso, fala]).motivo).to eq('sem_fonte')
      end
      expect(publicar([curso, 'Custa 97 reais']).texto).to eq('Custa 97 reais')

      casa = cuidado('Casa por 97 mil reais', 'price' => '97 mil reais')
      expect(publicar([casa, 'Sai por R$ 97'], cares: [casa]).motivo).to eq('sem_fonte')
      expect(publicar([casa, 'Sai por R$ 97 mil'], cares: [casa]).texto).to eq('Sai por R$ 97 mil')

      duas = cuidado('Sinal de R$ 97 e casa por R$ 97 mil', 'price' => 'R$ 97')
      expect(publicar([duas, "A casa, [#{duas.id}.preco.1] mil"], cares: [duas]).texto).to eq('A casa, R$ 97 mil')
    end

    it 'o preço que a dona escreveu sem a moeda sai com ela' do
      care = cuidado('Mentoria 497', 'price' => '497')

      expect(publicar([care, "Fica R$ [#{care.id}.preco.1]"], cares: [care]).texto).to eq('Fica R$ 497')
    end

    it 'o link com um emoji colado passa' do
      expect(publicar([curso, "Aqui 👉[#{curso.id}.link.1]"]).texto).to eq('Aqui 👉casalume.example/curso')
    end

    it 'número só sai se estiver no texto do produto ou numa das fontes', :aggregate_failures do
      expect(publicar([curso, 'São 3 aulas.']).texto).to eq('São 3 aulas.')
      expect(publicar([nil, 'Atendemos até as 18h.'], fontes: ['Aberto das 9h às 18h']).texto).to eq('Atendemos até as 18h.')
      expect(publicar([curso, 'Faço por R$ 90 hoje'])).to have_attributes(texto: nil, motivo: 'sem_fonte')
      expect(publicar([curso, 'O curso é muito bom!']).texto).to eq('O curso é muito bom!')
    end

    it 'o horário que a dona escreveu no produto, com traço, sai por partes' do
      estudio = cuidado('Estúdio aberto 9h-18h, sessão por R$ 97', 'price' => 'R$ 97')

      expect(publicar([estudio, 'Abrimos das 9h às 18h.'], cares: [estudio]).texto).to eq('Abrimos das 9h às 18h.')
    end

    it 'endereço trocado por uma letra, ou que não abre, é barrado', :aggregate_failures do
      quebrado = cuidado('Aula em casalume.example/velho', 'broken_link' => 'casalume.example/velho')

      expect(publicar([curso, 'Veja casalume.example/curs']).motivo).to eq('sem_fonte')
      expect(publicar([quebrado, 'Veja casalume.example/velho'], cares: [quebrado]).motivo).to eq('sem_fonte')
      expect(publicar([curso, 'Escreva para oi@casalume.example']).motivo).to eq('sem_fonte')
    end
  end
end
