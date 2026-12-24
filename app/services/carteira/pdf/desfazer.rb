# O "Desfazer" de quem acabou de guardar o primeiro PDF de um seguro (#4148): o PDF sai e o seguro volta a ser o que era, com os
# campos que a pessoa trocou pelo que o PDF diz (Carteira::Pdf::Aceitar), a origem e o dono (Carteira::DonoDoSeguro). Apagar o PDF pelo
# menu é outra coisa: só tira o arquivo (Carteira::Pdf#tirar).
#
# - A `marca` fica no passo `pdf_anexado`, só quando o seguro não tinha PDF: trocar um PDF por outro não se desfaz. Ela não sai na
#   história (Carteira::Historia).
# - Só desfaz o PDF que a própria pessoa guardou (`passo`), e só se ele ainda é o do seguro: senão, `nada_para_desfazer`, e o PDF que
#   está lá fica.
# - O campo que alguém trocou depois fica como está, e as duas datas também, se uma delas voltar deixaria o fim antes do começo. O dono
#   volta junto com o número ou, se o número é o mesmo, só se ainda é o que este PDF deixou.
class Carteira::Pdf::Desfazer
  CHAVE = 'volta'.freeze
  # O id do passo com o que mudou junto.
  MUDANCAS = 'mudancas_em'.freeze
  DONO_DEPOIS = 'dono_depois'.freeze
  DATAS = %w[comeca termina].freeze
  DO_PDF = [Carteira::Pdf::ANEXADO, Carteira::Pdf::TIRADO].freeze

  # Antes de guardar o PDF. -> os valores do passo `pdf_anexado`.
  def self.marca(apolice)
    return {} if apolice.pdf.attached?

    { CHAVE => { 'dono' => Carteira::DonoDoSeguro.lacrar(apolice.dono_documento), 'numero' => apolice.numero_chave, 'origem' => apolice.origem } }
  end

  # O PDF entrou: os valores do passo `pdf_anexado`, com o dono que ficou no seguro.
  def self.com_o_dono_de_agora(marca, apolice)
    return marca unless marca[CHAVE]

    marca.merge(CHAVE => marca[CHAVE].merge(DONO_DEPOIS => Carteira::DonoDoSeguro.lacrar(apolice.dono_documento)))
  end

  # O dono foi lido neste PDF depois de ele entrar (Carteira::DonoPeloPdfJob, Carteira::Pdf::Completar): sai junto com ele.
  def self.dono_lido_no_pdf(apolice)
    passo = ultimo_passo(apolice)
    passo.update!(valores: com_o_dono_de_agora(passo.valores, apolice)) if passo&.tipo == Carteira::Pdf::ANEXADO
    Carteira::Pdf::Conferencia.dono_lido_no_pdf(apolice)
  end

  def self.ultimo_passo(apolice) = apolice.eventos.where(tipo: DO_PDF).order(:id).last

  # passo: o id do `pdf_anexado` que a pessoa quer desfazer.
  def initialize(apolice, user:, passo:)
    @apolice = apolice
    @user = user
    @passo = passo.to_i
  end

  def call
    arquivo = @apolice.with_lock(requires_new: true) { voltar }
    arquivo.purge_later
    @apolice
  rescue ActiveRecord::RecordNotUnique
    recusar('apolice_repetida')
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
    passo = self.class.ultimo_passo(@apolice)
    passo.valores[CHAVE] if passo && passo.id == @passo && passo.tipo == Carteira::Pdf::ANEXADO && passo.user_id == @user&.id
  end

  def devolver(marca)
    mudancas = mudancas_que_voltam(marca)
    volta_o_dono = volta_o_dono?(marca, mudancas)
    campos = mudancas.to_h { |mudanca| [Carteira::Campos::COLUNAS.fetch(mudanca['campo']), mudanca['antes']] }
    @apolice.assign_attributes(Carteira::Campos.com_as_chaves(campos))
    @apolice.dono_documento = Carteira::DonoDoSeguro.abrir(marca['dono']) if volta_o_dono && @apolice.numero_chave == marca['numero']
    @apolice.origem = marca['origem'] if @apolice.origem == 'pdf'
    @apolice.save!
    anotar('corrigido', valores: { campos: mudancas.pluck('campo') }, mudancas: ao_contrario(mudancas)) if mudancas.any?
  end

  def volta_o_dono?(marca, mudancas)
    mudancas.pluck('campo').include?('numero') || @apolice.dono_documento == Carteira::DonoDoSeguro.abrir(marca[DONO_DEPOIS])
  end

  def mudancas_que_voltam(marca)
    passo = @apolice.eventos.find_by(id: marca[MUDANCAS]) if marca[MUDANCAS]
    return [] if passo.nil?

    trocados = trocados_depois(passo)
    voltam = Array(passo.mudancas).select { |mudanca| trocados.exclude?(mudanca['campo']) && como_ficou?(mudanca) }
    datas_fecham?(voltam) ? voltam : voltam.reject { |mudanca| DATAS.include?(mudanca['campo']) }
  end

  # Do dado pessoal a história não guarda o valor: só ela diz que alguém o trocou depois.
  def trocados_depois(passo)
    @apolice.eventos.where('id > ?', passo.id).flat_map { |outro| Array(outro.mudancas).pluck('campo') }
  end

  def como_ficou?(mudanca)
    Carteira::Campos.desfeito(mudanca, Carteira::Campos.guardado(@apolice[Carteira::Campos::COLUNAS.fetch(mudanca['campo'])])).first
  end

  def datas_fecham?(voltam)
    antes = voltam.to_h { |mudanca| [mudanca['campo'], mudanca['antes']] }
    comeca, termina = DATAS.map { |campo| (antes.key?(campo) ? antes[campo] : @apolice[Carteira::Campos::COLUNAS.fetch(campo)])&.to_date }
    termina.present? && (comeca.nil? || comeca <= termina)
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
