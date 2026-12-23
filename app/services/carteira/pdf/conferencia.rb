# O toque da corretora no PDF que está diferente do cadastro (#4066). O aviso é o de Carteira::Coberturas::Diferenca, guardado
# no seguro: a tela diz só o que usar, e os valores são sempre os guardados aqui.
#
# `usar`:
# - `pdf`: o número e as datas do cadastro passam a ser os do PDF. É correção de gente: fica na história e em `corrigido_a_mao`;
# - `cadastro`: nada muda no cadastro, e o PDF vale assim mesmo;
# - `certo`: o PDF que parecia de outro segurado é deste seguro. O que sobrar de diferente continua como aviso;
# - `apolice_nova`: o PDF é da renovação. Nasce o seguro novo (Carteira::Renovacao::ApoliceNova) com o que foi lido, o PDF passa
#   para ele e este fica renovado. Devolve o seguro novo.
# Conferido o PDF, as coberturas são lidas em seguida (Carteira::Coberturas.pedir).
#
# `desfazer` devolve o cadastro e o aviso, sem ler de novo. Pedir de novo não muda nada. A apólice nova não se desfaz por aqui.
#
# O dono do seguro (Carteira::DonoDoSeguro) não muda no toque: o CPF lido no PDF não é guardado. O seguro sem dono, e a apólice
# nova que o PDF diz ser de outro documento, têm o dono lido no próprio PDF (Carteira::DonoPeloPdfJob).
#
# Recusas (CustomExceptions::CarteiraRecusa): `pdf_ja_conferido` (outra pessoa já resolveu, ou o aviso agora é outro),
# `apolice_repetida` (o número já é de outro seguro da conta), `nao_e_apolice`, `termina_antes`, `nada_para_desfazer`,
# `pedido_invalido` e as de Carteira::Renovacao::ApoliceNova.
class Carteira::Pdf::Conferencia
  COBERTURAS = Carteira::Coberturas
  DIFERENCA = Carteira::Coberturas::Diferenca
  PDF = 'pdf'.freeze
  CADASTRO = 'cadastro'.freeze
  CERTO = 'certo'.freeze
  APOLICE_NOVA = 'apolice_nova'.freeze
  CABE = { DIFERENCA::IGUAL => [PDF, CADASTRO], DIFERENCA::RENOVACAO => [APOLICE_NOVA, CADASTRO], DIFERENCA::OUTRO => [CERTO] }.freeze
  # Nestes, só trocar o PDF resolve.
  SEM_SAIDA = { DIFERENCA::NUMERO => 'apolice_repetida', DIFERENCA::NAO_E_APOLICE => 'nao_e_apolice' }.freeze
  # O que pode ter dado número ou seguro novo a quem não tinha dono.
  DIZEM_O_DONO = [PDF, APOLICE_NOVA].freeze

  # O aviso que espera a corretora, ou nil.
  def self.aviso(apolice)
    COBERTURAS.de(apolice).to_h['diferente'] unless apolice.cancelado_em
  end

  # Quem só pode ver não fica sabendo do aviso. quem: como o Pundit recebe.
  def self.pode?(quem)
    quem.present? && ContactPolicy.new(quem, Contact).update?
  end

  def initialize(apolice, user:)
    @apolice = apolice
    @user = user
  end

  # -> o seguro como ficou, ou a apólice nova.
  def usar(o_que)
    recusar('pedido_invalido') unless CABE.values.flatten.include?(o_que)

    seguro = @apolice.with_lock(requires_new: true) { resolver(o_que) }
    Carteira::DonoPeloPdfJob.pedir(seguro) if DIZEM_O_DONO.include?(o_que)
    COBERTURAS.pedir(seguro, agora: true)
    seguro
  rescue ActiveRecord::RecordNotUnique
    recusar('apolice_repetida')
  end

  def desfazer
    @apolice.with_lock(requires_new: true) do
      next if self.class.aviso(@apolice)

      marca = @apolice.coberturas.to_h['conferido'].to_h
      recusar('nada_para_desfazer') unless marca['aviso']
      voltar(marca)
    end
    @apolice
  rescue ActiveRecord::RecordNotUnique
    recusar('apolice_repetida')
  end

  private

  def resolver(o_que)
    @aviso = self.class.aviso(@apolice)
    recusar('pdf_ja_conferido') if @aviso.nil?
    caso = @aviso['caso']
    recusar(SEM_SAIDA.fetch(caso, 'pdf_ja_conferido')) unless CABE.fetch(caso, []).include?(o_que)

    return guardar_a_nova if o_que == APOLICE_NOVA

    case o_que
    when PDF then usar_o_pdf
    when CADASTRO then COBERTURAS.gravar(@apolice, **conferido(CADASTRO))
    when CERTO then e_deste_seguro
    end
    @apolice
  end

  def conferido(o_que, **mais)
    COBERTURAS.conferido(@apolice.pdf.blob_id, { 'usar' => o_que, 'aviso' => @aviso, **@aviso.slice('outro_documento'), **mais })
  end

  def usar_o_pdf
    novos = @aviso.slice(*DIFERENCA.diferentes(@apolice, @aviso))
    conferir_vigencia(novos)
    campos = novos.keys.map { |nome| campo(nome) }
    antes = novos.keys.index_with { |nome| Carteira::Campos.guardado(@apolice[nome]) }
    marca = conferido(PDF, 'antes' => antes, 'marcados' => campos - @apolice.corrigido_a_mao, 'sem_dono' => @apolice.dono_documento.nil?)
    trocar(novos, corrigido_a_mao: @apolice.corrigido_a_mao | campos, **marca)
  end

  def e_deste_seguro
    sobrou = DIFERENCA.sem_o_segurado(@apolice, @aviso)
    recusar(SEM_SAIDA[DIFERENCA::NUMERO]) if sobrou && sobrou['caso'] == DIFERENCA::NUMERO
    COBERTURAS.gravar(@apolice, **(sobrou ? COBERTURAS.a_conferir(@apolice.pdf.blob_id, sobrou) : conferido(CERTO)))
  end

  def guardar_a_nova
    dono = @apolice.dono_documento unless @aviso['outro_documento']
    nova = Carteira::Renovacao::ApoliceNova.new(@apolice, da_nova, user: @user, origem: 'pdf', documento: dono).call
    passar_o_pdf(nova)
    nova
  end

  # O tipo e a seguradora que o PDF não disse são os deste seguro. O resto que ele não disse fica sem.
  def da_nova
    tipos = [@aviso['tipo'], @apolice.tipo].compact
    { 'tipo' => tipos.find { |tipo| tipo != Carteira::Renovacao::Ligar::RAMO_DESCONHECIDO } || tipos.first,
      'seguradora' => @aviso['seguradora'] || @apolice.seguradora, 'numero' => @aviso['numero'], 'comeca' => @aviso['inicio_vigencia'],
      'termina' => @aviso['fim_vigencia'], 'valor' => Carteira::Campos.em_reais(@aviso['valor_centavos']), 'bem' => @aviso['bem'] }
  end

  # O mesmo arquivo, sem cópia. O aviso sai daqui com ele, e na apólice nova ele já chega conferido.
  def passar_o_pdf(nova)
    arquivo = @apolice.pdf.blob
    arquivo.update!(filename: "apolice-#{nova.id}.pdf")
    nova.pdf = arquivo
    nova.save!
    @apolice.pdf.detach
    COBERTURAS.esquecer(@apolice)
    COBERTURAS.gravar(nova, **COBERTURAS.conferido(arquivo.id, { 'usar' => APOLICE_NOVA, **@aviso.slice('outro_documento') }))
    @apolice.eventos.create!(tipo: Carteira::Pdf::TIRADO, quando: Time.current, user: @user)
    nova.eventos.create!(tipo: Carteira::Pdf::ANEXADO, quando: Time.current, user: @user)
  end

  def voltar(marca)
    aviso = COBERTURAS.a_conferir(@apolice.pdf.blob_id, marca['aviso'])
    return COBERTURAS.gravar(@apolice, **aviso) unless marca['antes']

    # O dono que o PDF disse depois do toque valia para o número do PDF.
    aviso[:dono_documento] = nil if marca['sem_dono']
    trocar(marca['antes'], corrigido_a_mao: @apolice.corrigido_a_mao - marca['marcados'], **aviso)
  end

  # novos: { coluna => valor }. junto: as colunas que entram na mesma gravação.
  def trocar(novos, **junto)
    mudancas = novos.map { |nome, depois| Carteira::Campos.mudanca(campo(nome), Carteira::Campos.guardado(@apolice[nome]), depois) }
    junto[:numero_chave] = Carteira::Chave.numero(novos['numero']).presence if novos.key?('numero')
    @apolice.update!(**novos.symbolize_keys, **junto)
    @apolice.eventos.create!(tipo: 'corrigido', quando: Time.current, user: @user, valores: { campos: mudancas.pluck(:campo) },
                             mudancas: mudancas)
  end

  # Com o que já está gravado: o PDF pode ter dito só uma das datas. As duas em AAAA-MM-DD.
  def conferir_vigencia(novos)
    comeca, termina = %w[inicio_vigencia fim_vigencia].map { |nome| novos[nome] || Carteira::Campos.guardado(@apolice[nome]) }
    recusar('termina_antes') if comeca && termina < comeca
  end

  def campo(nome) = Carteira::ItemLido::DA_TELA.key(nome)

  def recusar(codigo)
    raise CustomExceptions::CarteiraRecusa.new(codigo), cause: nil
  end
end
