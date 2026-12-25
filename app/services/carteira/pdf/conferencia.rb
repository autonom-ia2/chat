# O toque da corretora no PDF que está diferente do cadastro (#4066). O aviso é o de Carteira::Coberturas::Diferenca, guardado
# no seguro: a tela diz só o que usar, e os valores são sempre os guardados aqui.
#
# `versao`: o aviso que a pessoa estava vendo. Se o de agora é outro (o PDF foi trocado, ou lido de novo), o toque não vale para ele.
#
# `usar`:
# - `pdf`: o número e as datas do cadastro passam a ser os do PDF. É correção de gente: fica na história e em `corrigido_a_mao`;
# - `cadastro`: nada muda no cadastro, e o PDF vale assim mesmo;
# - `certo`: o PDF que parecia de outro segurado é deste seguro. O que sobrar de diferente continua como aviso;
# - `apolice_nova`: o PDF é da renovação. Nasce o seguro novo (Carteira::Renovacao::ApoliceNova) com o que foi lido, o PDF passa
#   para ele e este fica renovado. Devolve o seguro novo.
# - `e_apolice`: a IA disse que o PDF não é uma apólice, e é (#4222). Nada muda no cadastro, e a leitura não pergunta isso de novo.
# Conferido o PDF, as coberturas são lidas em seguida (Carteira::Coberturas.pedir).
#
# `desfazer` devolve o cadastro, o dono do seguro e o aviso, sem ler de novo. Pedir de novo não muda nada. A apólice nova não se desfaz
# por aqui. Corrigido o número ou uma data depois do toque, não há o que desfazer: a marca sai (Carteira::ComCoberturas).
#
# O CPF lido no PDF não é guardado. Quando o número muda para o de outra apólice, o dono do seguro (Carteira::DonoDoSeguro) só fica
# se o documento do PDF era o mesmo; se não, sai, como em Carteira::Corrigir. Também sai quando o PDF conferido tem outro documento
# e não tem outro número. O de antes fica cifrado na marca da conferência, e o desfazer o devolve junto com o número, ou, sem trocar o
# número, se ninguém disse outro depois. O seguro sem dono, e a apólice nova que o PDF diz ser de outro documento, têm o dono lido no
# próprio PDF (Carteira::DonoPeloPdfJob).
#
# Recusas (CustomExceptions::CarteiraRecusa): `pdf_ja_conferido` (outra pessoa já resolveu, ou o aviso agora é outro),
# `apolice_repetida` (o número já é de outro seguro da conta), `nao_e_apolice`, `termina_antes`, `nada_para_desfazer`,
# `pedido_invalido` e as de Carteira::Renovacao::ApoliceNova.
class Carteira::Pdf::Conferencia
  COBERTURAS = Carteira::Coberturas
  DIFERENCA = Carteira::Coberturas::Diferenca
  LIDAS = %w[linhas incompleta pagamento so_dele].freeze
  PDF = 'pdf'.freeze
  CADASTRO = 'cadastro'.freeze
  CERTO = 'certo'.freeze
  APOLICE_NOVA = 'apolice_nova'.freeze
  E_APOLICE = 'e_apolice'.freeze
  CABE = { DIFERENCA::IGUAL => [PDF, CADASTRO], DIFERENCA::RENOVACAO => [APOLICE_NOVA, CADASTRO], DIFERENCA::OUTRO => [CERTO],
           DIFERENCA::NAO_E_APOLICE => [E_APOLICE] }.freeze
  # Nestes, só trocar o PDF resolve.
  SEM_SAIDA = { DIFERENCA::NUMERO => 'apolice_repetida', DIFERENCA::NAO_E_APOLICE => 'nao_e_apolice' }.freeze

  # O aviso que espera a corretora, ou nil.
  def self.aviso(apolice)
    COBERTURAS.de(apolice).to_h['diferente'] unless apolice.cancelado_em
  end

  # Um resumo do arquivo e do aviso, que não diz nada do que está neles. Ordenado: o banco não guarda a ordem das chaves. A placa vista
  # depois (`mesmo_carro`) não muda o que a pessoa está vendo.
  def self.versao(apolice, aviso)
    Digest::SHA256.hexdigest([apolice.pdf.blob_id, aviso.except('mesmo_carro').sort].to_json)
  end

  # O dono que saiu na conferência foi lido no próprio PDF: o desfazer o tira. O que veio de outro lugar fica.
  def self.dono_lido_no_pdf(apolice)
    marca = apolice.coberturas.to_h['conferido'].to_h
    return unless marca['sem_dono']

    marca = marca.merge('dono_depois' => Carteira::DonoDoSeguro.lacrar(apolice.dono_documento))
    COBERTURAS.gravar(apolice, coberturas: apolice.coberturas.merge('conferido' => marca))
  end

  # Quem só pode ver não fica sabendo do aviso. quem: como o Pundit recebe.
  def self.pode?(quem)
    quem.present? && ContactPolicy.new(quem, Contact).update?
  end

  def initialize(apolice, user:)
    @apolice = apolice
    @user = user
  end

  # O bloco recebe o card aberto que a apólice nova vai fechar, já travado, e levanta se quem pede não pode fechá-lo.
  # -> o seguro como ficou, ou a apólice nova.
  def usar(o_que, versao:, &pode_fechar)
    recusar('pedido_invalido') unless versao.present? && CABE.values.flatten.include?(o_que)

    @pode_fechar = pode_fechar
    seguro = @apolice.with_lock(requires_new: true) { resolver(o_que, versao) }
    Carteira::DonoPeloPdfJob.pedir(seguro) if [CADASTRO, E_APOLICE].exclude?(o_que) || tem_o_numero?
    COBERTURAS.pedir(seguro, agora: true)
    seguro
  rescue ActiveRecord::RecordNotUnique
    recusar('apolice_repetida')
  end

  def desfazer(versao:)
    recusar('pedido_invalido') if versao.blank?

    @apolice.with_lock(requires_new: true) do
      next if versao?(self.class.aviso(@apolice), versao)

      marca = @apolice.coberturas.to_h.values_at('conferido', E_APOLICE).compact.first.to_h
      recusar('nada_para_desfazer') unless versao?(marca['aviso'], versao)
      voltar(marca)
    end
    @apolice
  rescue ActiveRecord::RecordNotUnique
    recusar('apolice_repetida')
  end

  private

  # A versão que a tela mandou é a deste aviso?
  def versao?(aviso, versao)
    aviso.present? && self.class.versao(@apolice, aviso) == versao
  end

  def resolver(o_que, versao)
    @aviso = self.class.aviso(@apolice)
    recusar('pdf_ja_conferido') unless versao?(@aviso, versao)
    caso = @aviso['caso']
    recusar(SEM_SAIDA.fetch(caso, 'pdf_ja_conferido')) unless CABE.fetch(caso, []).include?(o_que)

    return guardar_a_nova if o_que == APOLICE_NOVA

    resolver_aqui(o_que)
    @apolice
  end

  # O que se resolve neste seguro mesmo.
  def resolver_aqui(o_que)
    case o_que
    when PDF then usar_o_pdf
    when CADASTRO then so_conferir(CADASTRO)
    when CERTO then e_deste_seguro
    when E_APOLICE then COBERTURAS::EApolice.marcar(@apolice, { 'aviso' => @aviso })
    end
  end

  # lidas: o que já respondia ao cliente (`mesmo_carro`), para o desfazer devolver sem ler de novo.
  def conferido(o_que, **mais)
    lidas = @aviso['mesmo_carro'] ? { 'lidas' => @apolice.coberturas.slice(*LIDAS) } : {}
    COBERTURAS.conferido(@apolice.pdf.blob_id, { 'usar' => o_que, 'aviso' => @aviso, **lidas, **@aviso.slice('outro_documento'), **mais })
  end

  # dono: o que fica no seguro. Quando ele sai, ou o número muda, a marca guarda o de antes.
  def o_dono_de_antes(dono, outro_numero: false)
    return {} if dono && !outro_numero

    { 'sem_dono' => dono.nil?, 'dono' => Carteira::DonoDoSeguro.lacrar(@apolice.dono_documento) }
  end

  # Nada muda no número nem nas datas.
  def so_conferir(o_que)
    dono = @apolice.dono_documento unless de_outro_dono?
    COBERTURAS.gravar(@apolice, dono_documento: dono, **conferido(o_que, **o_dono_de_antes(dono)))
  end

  def usar_o_pdf
    novos = @aviso.slice(*DIFERENCA.diferentes(@apolice, @aviso))
    conferir_vigencia(novos)
    campos = novos.keys.map { |nome| campo(nome) }
    antes = novos.keys.index_with { |nome| Carteira::Campos.guardado(@apolice[nome]) }
    dono = @apolice.dono_documento unless outra_apolice?(novos) || de_outro_dono?
    marca = conferido(PDF, 'antes' => antes, 'marcados' => campos - @apolice.corrigido_a_mao,
                           **o_dono_de_antes(dono, outro_numero: novos.key?('numero')))
    trocar(novos, corrigido_a_mao: @apolice.corrigido_a_mao | campos, dono_documento: dono, **marca)
  end

  # O número muda, e o PDF tem outro documento, ou o seguro já tinha número e o PDF não disse que o segurado é o mesmo: o nome igual
  # pode ser de outra pessoa.
  def outra_apolice?(novos)
    novos.key?('numero') && (@aviso['outro_documento'] || (@apolice.numero_chave.present? && !@aviso['mesmo_documento']))
  end

  # O PDF tem outro CPF ou CNPJ, e não outro número, e a corretora disse que ele está certo: o dono é o que está no PDF. Se ele não
  # traz o número, não se sabe quem é.
  def de_outro_dono?
    @aviso['outro_documento'].present? && DIFERENCA.diferentes(@apolice, @aviso).exclude?('numero')
  end

  # O PDF tem o número deste seguro: pode dizer de quem ele é.
  def tem_o_numero?
    @aviso['numero'].present? && DIFERENCA.diferentes(@apolice, @aviso).exclude?('numero')
  end

  def e_deste_seguro
    sobrou = DIFERENCA.sem_o_segurado(@apolice, @aviso)
    recusar(SEM_SAIDA[DIFERENCA::NUMERO]) if sobrou && sobrou['caso'] == DIFERENCA::NUMERO
    return so_conferir(CERTO) if sobrou.nil?

    COBERTURAS.gravar(@apolice, **COBERTURAS.a_conferir(@apolice.pdf.blob_id, sobrou))
  end

  def guardar_a_nova
    conferir_o_card
    dono = @apolice.dono_documento unless @aviso['outro_documento']
    nova = Carteira::Renovacao::ApoliceNova.new(@apolice, da_nova, user: @user, origem: 'pdf', documento: dono).call
    passar_o_pdf(nova)
    nova
  end

  # Com o card travado, na ordem de quem o fecha (Carteira::Renovacao::Ligar): ele pode ter mudado de dono ou de etapa.
  def conferir_o_card
    card = @apolice.crm_card&.lock!
    @pode_fechar.call(card) if card&.open?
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
    aviso = COBERTURAS.a_conferir(@apolice.pdf.blob_id, marca['aviso'], marca['lidas'].to_h)
    # O dono que chegou depois do toque só valia com o PDF conferido, ou com o número dele.
    aviso[:dono_documento] = Carteira::DonoDoSeguro.abrir(marca['dono']) if volta_o_dono?(marca)
    return COBERTURAS.gravar(@apolice, **aviso) unless marca['antes']

    trocar(marca['antes'], corrigido_a_mao: @apolice.corrigido_a_mao - marca['marcados'], **aviso)
  end

  # A marca de antes de se guardar o dono não diz qual era.
  def volta_o_dono?(marca)
    return marca.key?('dono') || marca['sem_dono'] if marca['antes'].to_h.key?('numero')

    marca['sem_dono'] && dono_da_conferencia?(marca)
  end

  # Ninguém disse outro dono depois do toque.
  def dono_da_conferencia?(marca) = @apolice.dono_documento == Carteira::DonoDoSeguro.abrir(marca['dono_depois'])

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
