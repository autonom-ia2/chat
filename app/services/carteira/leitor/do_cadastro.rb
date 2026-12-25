# O papel confere com um seguro que já está na carteira (#4222)? A IA às vezes diz "não é uma apólice" do PDF certo, e o mesmo arquivo
# pode ter duas respostas. O que está no cadastro não muda: escritos no papel o número da apólice, o começo e o fim da vigência E o nome
# do segurado, os quatro, o PDF é aceito, seja qual for a resposta dela. Só o número não basta: o boleto e a proposta de renovação também
# o trazem.
#
# É comparação de valor inteiro com o que está escrito (Carteira::Leitor::Ancora), nunca interpretação de texto. O PDF de outra pessoa não
# tem os quatro, e segue pelas conferências de sempre.
#
# Dois jeitos de saber o seguro: quem chama já sabe qual é (`do_seguro`), ou ele é procurado na conta pelos números escritos no papel
# (`da_conta`, em Trazer por PDFs). Achados dois, não se sabe qual é: nenhum serve.
class Carteira::Leitor::DoCadastro
  include Carteira::Leitor::Reservado

  DATAS = %w[inicio_vigencia fim_vigencia].freeze

  def self.do_seguro(apolice) = new(->(_paginas) { [apolice] })

  def self.da_conta(account)
    new(lambda do |paginas|
      blocos = paginas.flat_map { |pagina| pagina.tokens.blocos + pagina.tokens.blocos_emendados_no_separador }
      chaves = blocos.uniq.map { |bloco| Carteira::Chave.numero(bloco) }.uniq.compact_blank
      Carteira::Apolice.where(account_id: account.id, de_fora: false, numero_chave: chaves).includes(:contact).to_a
    end)
  end

  def initialize(candidatos)
    @candidatos = candidatos
  end

  # paginas: as que foram à IA. -> os campos do leitor, com o que está no cadastro e foi achado no papel; nil quando não confere. O
  # documento do segurado fica de fora: aqui não se conferiu de quem ele é.
  def campos(paginas)
    ancora = Carteira::Leitor::Ancora.new(paginas)
    achados = @candidatos.call(paginas).filter_map { |apolice| do_papel(apolice, ancora) }
    achados.first if achados.one?
  end

  private

  def do_papel(apolice, ancora)
    escritos = { 'numero' => ancora.codigo(apolice.numero), 'segurado_nome' => ancora.escrito((apolice.company || apolice.contact).name),
                 **DATAS.index_with { |nome| ancora.data(apolice[nome]&.iso8601) } }
    { **escritos, 'tipo' => apolice.tipo, 'seguradora' => apolice.seguradora } if escritos.values.all?
  end
end
