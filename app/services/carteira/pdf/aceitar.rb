# Guardar o PDF anexado e lido (E6.2, #2899), com os campos que a pessoa escolheu trocar pelo que o PDF diz (`usar`).
# É o gravador do anexar, sobre o seguro da rota: não procura a apólice pela seguradora e pelo número como o gravador
# único (Carteira::Guardar), porque quem escolheu o seguro foi a pessoa.
#
# - A leitura é a do anexar deste seguro, já lida (Carteira::Pdf::Ler). Outra, de outro seguro, ou que já saiu
#   (limpa pela guarda) responde `leitura_expirou`; a que ainda está lendo, `leitura_nao_pronta`. A que já foi guardada devolve o seguro
#   como ficou: a resposta pode ter se perdido no caminho, e a pessoa tocou de novo.
# - `usar` só aceita nomes de campos da gaveta (Carteira::Campos); outro nome é pedido inválido. O campo que não é mais
#   mudança (o seguro foi corrigido no meio) é ignorado. Vazio é "Manter como está": guarda só o PDF.
# - Cada campo escolhido recebe o valor do PDF. O campo corrigido à mão continua marcado como corrigido (decisão D3: foi
#   decisão de gente). A vigência que termina antes de começar é recusada (`termina_antes`), sem gravar nada; a
#   seguradora, o número e o fim que já são de outro seguro da conta, `apolice_repetida`.
# - Com campo mudado, a história ganha `chegou_de_novo_pdf` com o antes e o depois (do nascimento, do sexo e do CEP do
#   segurado, só que mudaram: Carteira::Campos.mudanca); a origem do seguro sobe para `pdf` quando era mais fraca (a
#   planilha), como no gravador único.
# - O PDF do item vai para o seguro (troca o que estava, como guardar outro PDF) e a história ganha `pdf_anexado`. O
#   arquivo não é copiado: o mesmo arquivo passa do item para o seguro, e a leitura sai.
# - #4066: na conta que confere o PDF (Carteira::Coberturas.confere?), guardar por aqui vale como conferência: o que ficou diferente do
#   PDF foi escolha da pessoa, e as coberturas são lidas assim mesmo. O PDF da renovação, o de outro segurado e o que tem o
#   número de outro seguro não são conferidos por aqui: o aviso já fica no seguro (Carteira::Pdf::Conferencia). O segurado é
#   comparado com o dono de antes de guardar, e o documento do que é outro nunca vira o dono do seguro.
# Tudo numa transação, com o seguro travado.
class Carteira::Pdf::Aceitar
  DE_NOVO = Carteira::Guardar::DE_NOVO_DA.fetch('pdf')
  FORCA = Carteira::Guardar::FORCA
  # No passo `pdf_anexado`: a leitura de que o PDF veio.
  LEITURA = 'leitura_do_anexar'.freeze

  def initialize(apolice, user:)
    @apolice = apolice
    @user = user
  end

  def call(leitura_id, usar)
    usar = Array(usar).map(&:to_s)
    recusar('pedido_invalido') unless (usar - Carteira::Campos::COLUNAS.keys).empty?

    @apolice.with_lock(requires_new: true) { guardar(item_da(leitura_id), usar) unless ja_guardada?(leitura_id) }
    @apolice
  rescue ActiveRecord::RecordNotUnique
    recusar('apolice_repetida')
  end

  private

  # O PDF que está no seguro veio desta leitura.
  def ja_guardada?(leitura_id)
    passo = Carteira::Pdf::Desfazer.ultimo_passo(@apolice)
    passo&.tipo == Carteira::Pdf::ANEXADO && passo.valores.to_h[LEITURA].to_s == leitura_id.to_s && @apolice.pdf.attached?
  end

  def item_da(leitura_id)
    item = Carteira::LeituraItem.where(leitura_id: Carteira::Leitura.do_anexar.select(:id))
                                .find_by(leitura_id: leitura_id, account_id: @apolice.account_id, apolice_id: @apolice.id)
    recusar('leitura_expirou') unless item&.pdf&.attached? && %w[lendo lido].include?(item.estado)
    recusar('leitura_nao_pronta') if item.estado == 'lendo'
    item
  end

  def guardar(item, usar)
    o_que_mudou = Carteira::Pdf::OQueMudou.new(@apolice, item)
    antes = @apolice.numero_chave
    marca = Carteira::Pdf::Desfazer.marca(@apolice)
    mudou = trocar(o_que_mudou.valores.slice(*usar))
    marca[Carteira::Pdf::Desfazer::CHAVE]&.merge!(Carteira::Pdf::Desfazer::MUDANCAS => mudou.id) if mudou
    outra = antes && antes != @apolice.numero_chave
    do_pdf = Carteira::Coberturas::Diferenca.do_item(@apolice, item)
    # Antes de `dar_o_dono`: depois dele, o documento do PDF seria comparado com ele mesmo.
    aviso = do_pdf.call if Carteira::Coberturas.confere?(@apolice.account)
    # O PDF da renovação que manteve o número não diz de quem é o seguro que está terminando.
    dar_o_dono(item, outra: outra, aviso: aviso) if outra || !do_pdf.emenda?
    passar_o_pdf(item, marca)
    conferir(aviso, do_pdf)
    item.leitura.destroy!
  end

  # -> o passo da história, ou nil.
  def trocar(valores)
    return if valores.empty?

    novos = valores.transform_keys { |campo| coluna(campo) }
    conferir_vigencia(novos)
    mudancas = valores.map { |campo, depois| Carteira::Campos.mudanca(campo, Carteira::Campos.guardado(@apolice[coluna(campo)]), depois) }
    @apolice.update!(Carteira::Campos.com_as_chaves(novos).merge(origem: origem))
    @apolice.eventos.create!(tipo: DE_NOVO, quando: Time.current, user: @user, valores: {}, mudancas: mudancas)
  end

  # #4030: de quem é o seguro, pelo PDF que a pessoa guardou, se ele é deste seguro (depois de `trocar`, que pode ter aceitado
  # o número do PDF). Não é campo que ela escolhe. Trocado o número (`outra`), o dono de antes não fica, nem sem outro para pôr.
  # O PDF de outro segurado (`aviso`; #4066) não diz de quem é este.
  def dar_o_dono(item, outra:, aviso:)
    lido = Carteira::ItemLido.new(item)
    unless aviso.to_h['caso'] == Carteira::Coberturas::Diferenca::OUTRO || aviso.to_h['outro_documento']
      documento = Carteira::DonoDoSeguro.do_pdf(@apolice, %w[numero segurado_documento].index_with { |nome| lido.certo(nome) })
    end
    @apolice.update!(dono_documento: documento) if documento || outra
  end

  # aviso: o que continuou diferente depois de `trocar`.
  def conferir(aviso, do_pdf)
    return Carteira::Coberturas.esquecer(@apolice) unless Carteira::Coberturas.confere?(@apolice.account)

    if aviso && aviso['caso'] != Carteira::Coberturas::Diferenca::IGUAL
      Carteira::Coberturas.gravar(@apolice, **Carteira::Coberturas.a_conferir(@apolice.pdf.blob_id, aviso))
    elsif do_pdf.comparavel?
      Carteira::Coberturas.gravar(@apolice, **Carteira::Coberturas.conferido(@apolice.pdf.blob_id, { 'usar' => 'anexar' }))
    else
      Carteira::Coberturas.esquecer(@apolice)
    end
  end

  def coluna(campo)
    Carteira::Campos::COLUNAS.fetch(campo)
  end

  def conferir_vigencia(novos)
    comeca = novos.fetch(:inicio_vigencia, @apolice.inicio_vigencia)
    termina = novos.fetch(:fim_vigencia, @apolice.fim_vigencia)
    recusar('termina_antes') if comeca && termina && Date.parse(termina.to_s) < Date.parse(comeca.to_s)
  end

  # A fonte mais forte que já escreveu fica sendo a origem (conector > pdf > planilha); a feita à mão continua à mão.
  def origem
    return @apolice.origem if (FORCA.index(@apolice.origem) || FORCA.size) >= FORCA.index('pdf')

    'pdf'
  end

  # marca: a do Desfazer (Carteira::Pdf::Desfazer).
  def passar_o_pdf(item, marca)
    arquivo = item.pdf.blob
    @apolice.pdf = arquivo
    @apolice.save!
    item.pdf.detach
    @apolice.eventos.create!(tipo: Carteira::Pdf::ANEXADO, quando: Time.current, user: @user,
                             valores: { LEITURA => item.leitura_id.to_s, **Carteira::Pdf::Desfazer.com_o_dono_de_agora(marca, @apolice) })
  end

  def recusar(codigo)
    raise CustomExceptions::CarteiraRecusa.new(codigo), cause: nil
  end
end
