# Guardar o seguro que a pessoa tem em outra corretora (E6.5, #2899), a partir da leitura do PDF dele e do que a pessoa
# conferiu na tela. O seguro nasce `de_fora: true`, da pessoa da tela, com a corretora em que está e, se ela quis o
# lembrete da renovação, `lembrete_aceito_em`. A rotina da renovação só cria card para ele com o lembrete aceito.
#
# É um gravador próprio, e não o Carteira::Guardar, porque as regras são outras:
# - o Carteira::Guardar procura a apólice pela seguradora e pelo número em toda a conta e completa a que achar (ou recusa
#   por ser de outra pessoa). O seguro de fora não é da carteira da corretora: nunca completa nem muda uma apólice dela;
# - a repetição do seguro de fora é outra (decisão P4): o mesmo contato, já com um seguro de fora da mesma seguradora,
#   do mesmo tipo e com o mesmo fim de vigência. Aí nada é criado: o que já estava recebe a resposta do lembrete e volta
#   com `ja_estava`, para a tela dizer. O número pode faltar (o PDF de outra corretora nem sempre o traz);
# - o seguro sempre pertence ao contato da tela (nada de casar pessoa pelo documento do PDF), e o telefone e o e-mail
#   achados no PDF não vão para o contato (decisão P5).
#
# O que a pessoa conferiu (`campos`): `tipo`, `seguradora` e `termina` (obrigatórios) e `corretora`, `numero`, `comeca`,
# `valor` e `bem` (podem ficar vazios). O campo que veio vale como está na tela, inclusive vazio (#4126). O que não veio
# sai da leitura, só o achado com certeza; o valor a confirmar (escrito sem "R$") só com `confirmados: ['valor']`. O
# começo que cai depois do fim não entra. `querLembrete` é obrigatório: true ou false.
#
# O PDF do item passa para o seguro (o mesmo arquivo, sem cópia), a história ganha `chegou_de_fora` e `pdf_anexado`, e a
# leitura sai. Tudo numa transação, com o contato travado: dois cliques não criam dois seguros. Nada daqui vai para log.
#
# A resposta que se perdeu no caminho (#4126): a tela pede de novo, com uma leitura que já saiu. O seguro que ela criou
# (`valores.leitura` do `chegou_de_fora`) é devolvido, com a última resposta do lembrete e o último formulário, em vez de
# mandar a pessoa ler o PDF outra vez. O campo que alguém já corrigiu à mão no seguro fica.
class Carteira::DeFora::Guardar
  TEXTO_MAXIMO = 255
  CHEGOU = 'chegou_de_fora'.freeze
  VALOR = 'valor'.freeze
  # Os que podem ficar vazios e são lidos como no "Corrigir" do seguro.
  OPCIONAIS = %w[comeca valor bem].freeze
  PODE_GUARDAR = %w[lendo lido].freeze
  VIGENCIA = %i[inicio_vigencia fim_vigencia].freeze

  # O seguro devolvido já estava na ficha, de outra leitura?
  attr_reader :ja_estava

  # e_apolice: a IA disse que o PDF não é uma apólice, e a pessoa disse que é e escreveu os dados (#4222).
  def initialize(pessoa, user:, e_apolice: false)
    @pessoa = pessoa
    @account = pessoa.account
    @user = user
    @e_apolice = e_apolice
    @estados = e_apolice ? [*PODE_GUARDAR, 'recusado'] : PODE_GUARDAR
  end

  def call(leitura_id:, quer_lembrete:, campos:, confirmados: [])
    recusar('pedido_invalido') unless [true, false].include?(quer_lembrete) && (Array(confirmados) - [VALOR]).empty?

    campos = campos.to_h.stringify_keys
    dados = do_formulario(campos).merge(do_resto(campos))
    Carteira::Apolice.transaction do
      Contact.where(id: @pessoa.id).lock.load
      ja_guardado = desta_leitura(leitura_id)
      next acertar(ja_guardado, dados, quer_lembrete) if ja_guardado

      item = item_da(leitura_id)
      lido = do_lido(Carteira::ItemLido.new(item), Array(confirmados))
      devolver_repetido(dados, quer_lembrete) || gravar(item, lido.merge(dados), quer_lembrete)
    end
  rescue ActiveRecord::RecordNotUnique
    recusar('apolice_repetida')
  end

  private

  def desta_leitura(leitura_id)
    @pessoa.apolices.where(account_id: @account.id, de_fora: true).joins(:eventos)
           .where(carteira_apolice_eventos: { tipo: CHEGOU })
           .find_by("carteira_apolice_eventos.valores ->> 'leitura' = ?", leitura_id.to_s)
  end

  def acertar(apolice, dados, quer_lembrete)
    vigencia = { inicio_vigencia: apolice.inicio_vigencia, fim_vigencia: apolice.fim_vigencia }
    apolice.update!(com_comeco_que_cabe(vigencia.merge(dados.except(*corrigidas_a_mao(apolice)))))
    lembrar(apolice, quer_lembrete)
  end

  # As colunas dos campos corrigidos à mão, com a forma de comparação da seguradora e do número. O começo e o fim andam
  # juntos: o fim da tela com o começo corrigido poderia não caber, e a correção sairia.
  def corrigidas_a_mao(apolice)
    colunas = Carteira::Campos::COLUNAS.values_at(*apolice.corrigido_a_mao).compact
    colunas |= VIGENCIA if colunas.intersect?(VIGENCIA)
    colunas + colunas.map { |coluna| :"#{coluna}_chave" }
  end

  def devolver_repetido(dados, quer_lembrete)
    repetido = Carteira::Apolice.find_by(account_id: @account.id, contact_id: @pessoa.id, de_fora: true,
                                         **dados.slice(:tipo, :seguradora_chave, :fim_vigencia))
    return unless repetido

    @ja_estava = true
    lembrar(repetido, quer_lembrete)
  end

  def lembrar(apolice, quer_lembrete)
    apolice.update!(lembrete_aceito_em: (apolice.lembrete_aceito_em || Time.current if quer_lembrete))
    chegada = apolice.eventos.find_by(tipo: CHEGOU)
    chegada&.update!(valores: chegada.valores.merge('lembrete' => quer_lembrete))
    apolice
  end

  def item_da(leitura_id)
    item = Carteira::DeFora.item_da(@pessoa, leitura_id)
    recusar('leitura_expirou') unless item&.pdf&.attached? && @estados.include?(item.estado)
    recusar('leitura_nao_pronta') if item.estado == 'lendo'
    item
  end

  def do_formulario(campos)
    tipo = campos['tipo'].to_s
    seguradora = campos['seguradora'].to_s.strip
    corretora = campos['corretora'].to_s.strip
    recusar(tipo.empty? ? 'falta_tipo' : 'tipo_desconhecido') unless Carteira::Apolice::TIPOS.include?(tipo)
    recusar('falta_seguradora') if seguradora.empty?
    recusar('texto_longo') if [seguradora, corretora, *campos.values_at('numero', 'bem')].any? { |texto| texto.to_s.length > TEXTO_MAXIMO }

    { tipo: tipo, seguradora: seguradora, seguradora_chave: Carteira::Chave.seguradora(seguradora), fim_vigencia: termina(campos['termina']),
      corretora_de_fora: corretora.presence }
  end

  def termina(valor)
    recusar('falta_termina') if valor.blank?
    Date.iso8601(valor.to_s)
  rescue Date::Error
    recusar('data_invalida')
  end

  def do_resto(campos)
    resto = Carteira::LeituraDoPedido.new(campos.slice(*OPCIONAIS)).atributos
    campos.key?('numero') ? resto.merge(do_numero(campos['numero'].to_s.strip)) : resto
  end

  def do_lido(lido, confirmados)
    valor = lido.certo('valor_centavos') || (lido.valor('valor_centavos') if confirmados.include?(VALOR))
    do_numero(lido.certo('numero')).merge(bem: lido.certo('bem'), dono_documento: Carteira::DonoDoSeguro.canonico(lido.certo('segurado_documento')),
                                          ramo_original: lido.certo('ramo_original'), valor_centavos: valor,
                                          inicio_vigencia: data_lida(lido.certo('inicio_vigencia')))
  end

  def com_comeco_que_cabe(dados)
    comeca = dados[:inicio_vigencia]
    dados.merge(inicio_vigencia: (comeca if comeca && comeca <= dados[:fim_vigencia]))
  end

  # O número e a chave dele andam juntos: o número sem forma de comparação não entra.
  def do_numero(numero)
    chave = Carteira::Chave.numero(numero).presence if numero
    chave ? { numero: numero, numero_chave: chave } : { numero: nil, numero_chave: nil }
  end

  def data_lida(valor)
    Date.iso8601(valor.to_s) if valor.present?
  rescue Date::Error
    nil
  end

  def gravar(item, dados, quer_lembrete)
    apolice = Carteira::Apolice.create!(com_comeco_que_cabe(dados).merge(account: @account, contact: @pessoa, origem: 'pdf', de_fora: true,
                                                                         lembrete_aceito_em: (Time.current if quer_lembrete)))
    apolice.eventos.create!(tipo: CHEGOU, quando: Time.current, user: @user, valores: { lembrete: quer_lembrete, leitura: item.leitura_id })
    passar_o_pdf(item, apolice)
    Carteira::Coberturas::EApolice.marcar(apolice) if @e_apolice
    item.leitura.destroy!
    apolice
  end

  def passar_o_pdf(item, apolice)
    apolice.pdf = item.pdf.blob
    apolice.save!
    item.pdf.detach
    apolice.eventos.create!(tipo: Carteira::Pdf::ANEXADO, quando: Time.current, user: @user)
  end

  # Só o código: sem a causa, que pode ser a mensagem do banco com o número da apólice.
  def recusar(codigo)
    raise CustomExceptions::CarteiraRecusa.new(codigo), cause: nil
  end
end
