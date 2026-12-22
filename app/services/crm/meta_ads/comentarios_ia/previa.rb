# IA cuida dos comentários (#2212, A2): os exemplos do passo "como fica" da tela do dono (CuidarDono). Com o "para
# quem" que o dono escreveu, a IA lê alguns comentários do post que esperam resposta e mostra um que receberia o
# privado e um em que "aqui não se aplica". É a mesma decisão que o motor vai tomar depois (Classificador), não um
# palpite da tela.
#
# - Lê até LIMITE comentários, os mais recentes (a Fonte já os ordena), e para assim que tem os dois exemplos.
# - Sem comentário que receberia, `recebe: { sample: true }`: a tela mostra um exemplo dito como exemplo, nunca um
#   comentário inventado como real. Sem exemplo de "não se aplica", `nao: nil`.
# - O texto dos exemplos vai só na resposta à tela (dado de terceiro, lido ao vivo); nada é gravado.
# - A legenda do post (#2424), lida pela Fonte, vai ao Classificador como no motor.
# - A foto (#2454) é a leitura do post da rede de cada comentário, como no motor: no anúncio que roda no Instagram e no
#   Facebook, cada comentário decide com a foto do post da própria rede (nil quando aquela rede ainda não tem leitura).
# - IA fora do ar: `status: 'ai_unavailable'`, nunca uma prévia vazia que pareceria "ninguém recebe".
# - Também `resposta` (#2454): a primeira resposta de outra pessoa dentro
#   de um dos comentários lidos, decidida com o de cima (como o motor faz), com o `kind` ('recebe' ou 'nao') e o
#   comentário de cima em `parent`. nil quando não há resposta ou a decisão não é nenhuma das duas. A tela não promete
#   o privado a ela: a Meta decide se aceita o privado em resposta. Cada exemplo leva também o `id` do
#   comentário: a tela põe a resposta dentro do cartão do comentário de cima quando ele é um dos exemplos.
# - #2458: o exemplo que recebe leva o que a IA escreveria para ele
#   (`written: { dm:, comment: }`, Escrita#textos, a mesma do motor; `comment` nil quando vale o preço do dono), ou
#   `kept_for_owner: true` quando o agente não saberia responder. Nas frases fixas (sem agente que possa escrever),
#   nenhum dos dois: a tela mostra a mensagem e a frase do dono. O assunto proibido do dono (`assunto_proibido`) dá o
#   exemplo `dono`: um comentário que ficaria com ele. O que o dono escreveu antes (ficha, nota, mensagem) vem do
#   cuidado gravado (`base`).
# - #3306: com a resposta no comentário, também `publico`: a primeira pergunta do post que a IA responderia ali, com a
#   resposta (`answer`), ou nil. A que o agente não sabe responder não vira exemplo, e depois de ESCRITAS_DO_PUBLICO ele para
#   de tentar. Sem o privado, `recebe` é nil: ninguém receberia.
# - #4039: só no comentário, `material`: o comentário que pediu o que o post promete, se um dos lidos for assim. Fica com o dono. A prévia
#   não lê comentário a mais para achá-lo.
# - Roda na requisição, e o rack-timeout corta em 15 s: passado TEMPO_DE_BUSCA, para de ler comentários e mostra os exemplos que achou. A
#   leitura que já começou tem de acabar até TEMPO_DAS_LEITURAS (`prazo`); a que não acaba não leva junto os exemplos já achados.
#   A escrita acaba até TEMPO_TOTAL e nem começa com menos de ESCRITA_MINIMA: sem ela, o exemplo vai com a mensagem do dono.
class Crm::MetaAds::ComentariosIa::Previa
  LIMITE = 10
  # Segundos, desde o começo.
  TEMPO_DE_BUSCA = 6
  TEMPO_DAS_LEITURAS = 13
  TEMPO_TOTAL = 14
  ESCRITA_MINIMA = 3
  RECEBE = %w[private price].freeze
  NAO_SE_APLICA = %w[no_reply].freeze
  AMOSTRA = { sample: true }.freeze
  PUBLICO = Crm::MetaAds::ComentariosIa::Classificador::NO_COMENTARIO
  ESCRITAS_DO_PUBLICO = 2

  # base: o cuidado gravado (ou nil). escrita: { assunto_proibido:, tom:, message: }, o que o dono escreveu agora na tela, só
  # com a escrita (sem `message`, vale a gravada). quem (#3306): { modes:, agent_id: } e como o privado chega
  # (ComoEntregaOPrivado) da tela, só os que vieram; o resto, do cuidado gravado.
  def initialize(account:, fonte:, para_quem:, base: nil, escrita: {}, quem: {}) # rubocop:disable Metrics/ParameterLists -- o rascunho da tela inteiro
    @account = account
    @quem = quem
    @fonte = fonte
    @para_quem = para_quem.to_s.strip
    @base = base
    @escrita = escrita.slice(:assunto_proibido, :tom, :message).transform_values { |valor| valor.to_s.strip.presence }
  end

  def call
    @comecou = agora
    lido = @fonte.ler
    return { status: lido[:status] } unless lido[:status] == 'ready'

    linhas = lido[:linhas].first(LIMITE)
    previa = exemplos(linhas)
    previa.merge(resposta: resposta(linhas))
  rescue Crm::MetaAds::ComentariosIa::Classificador::Erro => e
    Rails.logger.warn("[comentarios_ia] previa account=#{@account.id} ia=#{e.code}")
    { status: 'ai_unavailable' }
  end

  private

  def exemplos(linhas)
    achados = procurar(linhas)
    previa = { status: 'ready', recebe: (achados[:recebe] || AMOSTRA if care.no_privado?), nao: achados[:nao] }
    previa[:dono] = achados[:dono] if escreve?
    previa[:material] = achados[:material] unless care.no_privado?
    care.no_comentario? ? previa.merge(publico: achados[:publico]) : previa
  end

  # Para assim que tem um exemplo de cada tipo procurado.
  def procurar(linhas)
    linhas.each_with_object({}) do |linha, achados|
      break achados if passou_do_tempo? || procurados.all? { |tipo| achados.key?(tipo) }

      anotar(achados, linha)
    rescue Crm::MetaAds::ComentariosIa::Classificador::Indisponivel
      raise if achados.empty?

      break achados
    end
  end

  # O que a pergunta do comentário pode levar, com as outras duas da tela ainda por fazer: o convite da legenda e a segunda leitura.
  def prazo
    resto = TEMPO_DAS_LEITURAS - (agora - @comecou) - Crm::MetaAds::ComentariosIa::ConviteDaLegenda::PRAZO_NA_TELA -
            Crm::MetaAds::ComentariosIa::AceiteDoConvite::PRAZO_NA_TELA
    resto.clamp(1, Crm::MetaAds::ComentariosIa::Classificador::PRAZO)
  end

  def passou_do_tempo?
    agora - @comecou > TEMPO_DE_BUSCA
  end

  def agora
    Time.current
  end

  # Com a escrita e o assunto proibido, a prévia também procura um comentário sobre ele, até o LIMITE.
  def procurados
    @procurados ||= [(:recebe if care.no_privado?), :nao, (:publico if care.no_comentario?),
                     (:dono if escreve? && care.assunto_proibido.present?)].compact
  end

  # O primeiro comentário de cada tipo vira o exemplo.
  def anotar(achados, linha)
    decisao = classificador(linha).decidir!(linha[:text], prazo: prazo)
    tipo = tipo(decisao)
    return if tipo.nil? || achados.key?(tipo)
    return anotar_publico(achados, linha) if tipo == :publico

    achados[tipo] = tipo == :recebe ? com_a_escrita(exemplo(linha), linha, decisao) : exemplo(linha)
  end

  # #3306: a pergunta que o agente sabe responder no próprio comentário, com a resposta. Esgotadas as tentativas, nil.
  def anotar_publico(achados, linha)
    @escritas_do_publico = @escritas_do_publico.to_i + 1
    resposta = escrever(PUBLICO, linha)[:publico]
    return achados[:publico] = exemplo(linha).merge(answer: resposta) if resposta

    achados[:publico] = nil if @escritas_do_publico >= ESCRITAS_DO_PUBLICO
  end

  # #2458: o que a IA escreveria para o comentário que recebe, como o motor.
  def com_a_escrita(exemplo, linha, decisao)
    return exemplo unless escreve?

    textos = escrever(decisao, linha)
    return exemplo.merge(kept_for_owner: true) if textos.key?(:dono)
    return exemplo if textos.empty?

    exemplo.merge(written: { dm: privado_que_sai(textos[:privado], linha), comment: textos[:publico] })
  end

  # Os textos da Escrita, ou {} quando não cabem na requisição.
  def escrever(decisao, linha)
    resta = TEMPO_TOTAL - (agora - @comecou)
    return {} if resta < ESCRITA_MINIMA

    Timeout.timeout(resta) { escrita(linha).textos(decisao, comentario: linha[:text]) }
  rescue Timeout::Error
    {}
  end

  # A mesma escolha do motor (Mensagem): o escrito que não cabe com o convite e os botões dá lugar à mensagem do dono. Em só
  # para quem segue, a IA não escreve o privado.
  def privado_que_sai(escrito, linha)
    escrito && Crm::MetaAds::ComentariosIa::Mensagem.new(care, network: linha[:network], channel: caixa(linha)&.channel).corpo(escrito)
  end

  def caixa(linha)
    Inbox.find_by(id: linha[:inbox_id], account_id: @account.id)
  end

  def escrita(linha)
    Crm::MetaAds::ComentariosIa::Escrita.new(
      care: care, inbox: caixa(linha), legenda: @fonte.legenda,
      foto: Crm::MetaAds::ComentariosIa::Foto.texto_para_ia(@account, linha[:network], linha[:post_id])
    )
  end

  def escreve?
    return @escreve if defined?(@escreve)

    @escreve = Crm::MetaAds::ComentariosIa::Escrita.ligada?(@account)
  end

  def resposta(linhas)
    linha = linhas.find { |candidata| candidata[:respostas].present? }
    return if linha.nil? || passou_do_tempo?

    resposta = linha[:respostas].first
    tipo = tipo(classificador(linha).decidir!(resposta[:text], pai: linha[:text], prazo: prazo))
    return if tipo.nil? || %i[publico material].include?(tipo)

    { author: resposta[:author], text: resposta[:text], network: linha[:network], kind: tipo.to_s, parent: exemplo(linha) }
  rescue Crm::MetaAds::ComentariosIa::Classificador::Indisponivel
    nil
  end

  def tipo(decisao)
    return :recebe if RECEBE.include?(decisao)
    return :publico if decisao == PUBLICO
    return :dono if decisao == Crm::MetaAds::ComentariosIa::Classificador::DONO
    return :material if Crm::MetaAds::ComentariosIa::Cuidar::MATERIAL.include?(decisao)

    :nao if NAO_SE_APLICA.include?(decisao)
  end

  def exemplo(linha)
    { id: linha[:id].to_s, author: linha[:author], text: linha[:text], network: linha[:network] }
  end

  # Um por post (rede e id), para cada comentário decidir com a foto do próprio post.
  def classificador(linha)
    @classificadores ||= {}
    @classificadores[[linha[:network], linha[:post_id]]] ||= Crm::MetaAds::ComentariosIa::Classificador.new(
      care: care, legenda: @fonte.legenda, tela: true,
      foto: Crm::MetaAds::ComentariosIa::Foto.texto_para_ia(@account, linha[:network], linha[:post_id])
    )
  end

  # Com a escrita, o que o dono já escreveu (ficha, nota, mensagem, preço) e o que escreveu agora no passo 2.
  def care
    @care ||= Crm::MetaAdsCommentCare.new(account: @account, para_quem: @para_quem, **do_dono, **quem_responde)
  end

  # O arquivo entra pelo que já foi enviado: nada é gravado aqui.
  def quem_responde
    gravado = @base&.slice(:modes, :agent_id, :delivery, :invite_text, :button).to_h.symbolize_keys
    gravado[:file] = @base.file.blob if @base&.file&.attached?
    gravado.merge(@quem)
  end

  def do_dono
    return {} unless escreve?

    gravado = @base&.slice(:offer, :note, :message, :price_reply, :phrases).to_h.symbolize_keys
    gravado.merge(assunto_proibido: nil, tom: nil, **@escrita)
  end
end
