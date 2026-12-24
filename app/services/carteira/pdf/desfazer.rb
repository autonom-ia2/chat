# O "Desfazer" de quem acabou de guardar o primeiro PDF de um seguro (#4148): o PDF sai e o seguro volta a ser o que era, com os
# campos que a pessoa trocou pelo que o PDF diz (Carteira::Pdf::Aceitar), a origem e o dono (Carteira::DonoDoSeguro). Apagar o PDF pelo
# menu é outra coisa: só tira o arquivo (Carteira::Pdf#tirar).
#
# - A `marca` fica no passo `pdf_anexado`, só quando o seguro não tinha PDF: trocar um PDF por outro não se desfaz. Ela não sai na
#   história (Carteira::Historia).
# - Só desfaz o que a própria pessoa guardou, e só se ninguém pôs outro PDF nem apagou aquele: senão, `nada_para_desfazer`, e o PDF da
#   outra pessoa fica.
# - O campo que alguém trocou depois fica como está. Se foi o número, o dono de agora também.
class Carteira::Pdf::Desfazer
  CHAVE = 'volta'.freeze
  # O id do passo com o que mudou junto.
  MUDANCAS = 'mudancas_em'.freeze
  DO_PDF = [Carteira::Pdf::ANEXADO, Carteira::Pdf::TIRADO].freeze

  # Antes de guardar o PDF. -> os valores do passo `pdf_anexado`.
  def self.marca(apolice)
    return {} if apolice.pdf.attached?

    { CHAVE => { 'dono' => Carteira::DonoDoSeguro.lacrar(apolice.dono_documento), 'numero' => apolice.numero_chave, 'origem' => apolice.origem } }
  end

  def initialize(apolice, user:)
    @apolice = apolice
    @user = user
  end

  def call
    arquivo = @apolice.with_lock(requires_new: true) { voltar }
    arquivo.purge_later
    @apolice
  rescue ActiveRecord::RecordNotUnique
    recusar('apolice_repetida')
  rescue ActiveRecord::RecordInvalid
    recusar('termina_antes')
  end

  private

  def voltar
    marca = marca_do_ultimo
    recusar('nada_para_desfazer') unless marca && @apolice.pdf.attached?

    arquivo = @apolice.pdf.blob
    @apolice.pdf.detach
    Carteira::Coberturas.esquecer(@apolice)
    devolver(marca)
    anotar(Carteira::Pdf::TIRADO)
    arquivo
  end

  def marca_do_ultimo
    passo = @apolice.eventos.where(tipo: DO_PDF).order(:id).last
    passo.valores[CHAVE] if passo && passo.tipo == Carteira::Pdf::ANEXADO && passo.user_id == @user&.id
  end

  def devolver(marca)
    mudancas = mudancas_que_voltam(marca)
    campos = mudancas.to_h { |mudanca| [Carteira::Campos::COLUNAS.fetch(mudanca['campo']), mudanca['antes']] }
    @apolice.assign_attributes(Carteira::Campos.com_as_chaves(campos))
    @apolice.dono_documento = Carteira::DonoDoSeguro.abrir(marca['dono']) if @apolice.numero_chave == marca['numero']
    @apolice.origem = marca['origem'] if @apolice.origem == 'pdf'
    @apolice.save!
    anotar('corrigido', valores: { campos: mudancas.pluck('campo') }, mudancas: ao_contrario(mudancas)) if mudancas.any?
  end

  def mudancas_que_voltam(marca)
    passo = @apolice.eventos.find_by(id: marca[MUDANCAS]) if marca[MUDANCAS]
    Array(passo&.mudancas).select do |mudanca|
      Carteira::Campos.desfeito(mudanca, Carteira::Campos.guardado(@apolice[Carteira::Campos::COLUNAS.fetch(mudanca['campo'])])).first
    end
  end

  # O dado pessoal só se desfaz quando antes estava vazio: a história diz que ele mudou, e não de onde.
  def ao_contrario(mudancas)
    mudancas.map { |mudanca| Carteira::Campos.mudanca(mudanca['campo'], mudanca['depois'] || true, mudanca['antes']) }
  end

  def anotar(tipo, **dados)
    @apolice.eventos.create!(tipo: tipo, quando: Time.current, user: @user, **dados)
  end

  def recusar(codigo)
    raise CustomExceptions::CarteiraRecusa.new(codigo), cause: nil
  end
end
