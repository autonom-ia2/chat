# IA cuida dos comentários (#2458, PR 2 do #2436): a IA escreve a frase do comentário e a mensagem do privado para cada
# comentário, em vez das frases fixas do dono. Quem escreve é o agente da porta da caixa em que o comentário chegou
# (a do cuidado do post; no anúncio, a da rede do comentário), pelo
# Autonomia::Agents::Answerer no formato do comentário (Answerer::FormatoDoComentario), com a base dele (Retriever), sem
# ferramenta, sem busca na web e com o portão de confiança: o que o agente não sabe fica com o dono.
#
# - Atrás da flag do cuidado (Cuidar::FLAG, meta_ads_comentarios_ia): sem chave nova, decisão do Rodrigo (01/11). Quem
#   chama confere `ligada?`.
# - Recuo para as frases fixas, nunca mudo, pelos motivos da Porta (#2469: a mesma regra da tela de Agentes). O motivo
#   vai ao log só com ids (`recuo`), e o resultado diz qual foi.
# - O comentário, o de cima e o que se vê na foto são dado de terceiro: vão numa linha só, com o código do cuidado
#   (FormatoDoComentario.linha). O que o dono escreveu (a ficha, a nota, o tom) vai na regra do turno, como do dono.
# - A chave é sempre a da própria conta (ChaveDaConta, como o Classificador): sem ela, as frases fixas.
# - O privado leva a mensagem que o dono escreveu (#3306): o agente a recebe como o que a pessoa tem de receber, e adapta a
#   conversa em volta. O link ou o valor que sumir do texto dele faz sair a mensagem do dono, como ela está.
# - IA fora do ar: Classificador::Indisponivel, e o motor tenta de novo pelo job, antes de qualquer envio.
class Crm::MetaAds::ComentariosIa::Escrita
  # Só a etiqueta de custo da IA; a flag é a do cuidado.
  FEATURE = 'meta_ads_comentarios_ia_escreve'.freeze
  FORMATO = Autonomia::Agents::Answerer::FormatoDoComentario
  # O que pode estar colado a um link ou valor e não faz parte dele.
  PONTUACAO = '.,;:!?()[]"\'“”*'.freeze

  # status: :escrito (texto), :fica_com_o_dono (motivo: o agente não sabe, ou a resposta fora do formato) ou
  # :frases_fixas (motivo do recuo). material (#2487): no escrito, o nome dos arquivos só deste post ou anúncio de que a
  # resposta saiu ("Do seu material: …" no Testar).
  Resultado = Struct.new(:status, :texto, :motivo, :material, keyword_init: true) do
    def escrito? = status == :escrito
    def fica_com_o_dono? = status == :fica_com_o_dono
  end

  def self.ligada?(account)
    account&.feature_enabled?(Crm::MetaAds::ComentariosIa::Cuidar::FLAG) == true
  end

  # O passo 2 da tela, no Painel: o que gravar do que veio ({ temas:, assunto_proibido:, tom: }, só os que vieram:
  # pausar não apaga), e o que devolver (`writes`: a IA escreve as respostas). Sem a flag do cuidado, nada.
  def self.do_passo_2(account, escrita)
    return {} unless ligada?(account)

    escrita.slice(:temas, :assunto_proibido, :tom).to_h do |campo, valor|
      [campo, campo == :temas ? Array(valor).map { |tema| tema.to_s.strip }.compact_blank : valor.to_s.strip.presence]
    end
  end

  def self.no_painel(account, care)
    return {} unless ligada?(account)

    { writes: true, temas: Array(care.temas), assunto_proibido: care.assunto_proibido.to_s, tom: care.tom.to_s }
  end

  # inbox: a caixa em que o comentário chegou. legenda: o texto do post, lido na Meta. foto: o que a foto do post mostra
  # (Foto#texto_para_ia). ensaio (#3306): { agente:, material: } do agente que ainda não foi criado (Ensaio): ele escreve no
  # lugar do da Porta, e o texto do arquivo do dono vai na regra do turno, porque a base ainda não existe.
  # quem (#4009): quem comentou (Autonomia::Agents::QuemFala); a regra de como tratar a pessoa vai com o que o dono disse.
  def initialize(care:, inbox:, legenda: nil, foto: nil, ensaio: nil, quem: nil) # rubocop:disable Metrics/ParameterLists -- o que o agente lê
    @care = care
    @quem = quem
    @inbox = inbox
    @ensaio = ensaio
    @legenda = legenda.to_s.strip.presence
    @foto = foto.to_s.strip.presence
  end

  # Os dois textos de um comentário que recebe o privado (decisao 'private' ou 'price'), escritos ANTES de qualquer
  # envio: { privado:, publico:, material: }; { dono: motivo } quando o agente não sabe; {} nas frases fixas. O preço
  # que o dono escreveu (`price_reply`) vale no lugar da frase pública: só o privado é escrito. `material` (#2487, o
  # Testar em Agentes): os arquivos só deste post de que as respostas saíram; o motor não o usa.
  # Na decisão 'public' (#3306), só a resposta do próprio comentário (`no_comentario`). Em "só para quem segue", o privado é
  # o que o dono montou na tela, e a IA escreve só a frase do comentário.
  def textos(decisao, comentario:, pai: nil)
    return no_comentario(comentario, pai) if decisao == Crm::MetaAds::ComentariosIa::Classificador::NO_COMENTARIO

    @care.caminho_na?(rede) ? so_a_frase(decisao, comentario, pai) : privado_e_frase(decisao, comentario, pai)
  end

  # formato: um dos formatos do comentário (FORMATO::REGRAS). comentario: o texto de quem comentou; pai: o comentário de cima.
  def escrever(formato, comentario:, pai: nil)
    motivo = recuo
    return Resultado.new(status: :frases_fixas, motivo: motivo) if motivo

    responder(formato, comentario, pai)
  end

  # O motivo das frases fixas (na resposta só no comentário não há frase fixa: fica com o dono), ou nil quando o agente da
  # porta escreve. Uma vez por cuidado neste objeto.
  def recuo
    return @recuo if defined?(@recuo)

    @recuo = motivo_do_recuo
    Rails.logger.info("[comentarios_ia] frases fixas motivo=#{@recuo} account=#{@care.account_id} care=#{@care.id}") if @recuo
    @recuo
  end

  private

  # { publico:, material: } ou { dono: motivo }. Sem agente que escreva, também é do dono: a frase fixa diz "te chamei no
  # privado", e aqui não há privado.
  def no_comentario(comentario, pai)
    publico = escrever(FORMATO::SO_NO_COMENTARIO, comentario: comentario, pai: pai)
    publico.escrito? ? { publico: publico.texto, material: publico.material } : { dono: publico.motivo }
  end

  def privado_e_frase(decisao, comentario, pai)
    privado = escrever(FORMATO::PRIVADO, comentario: comentario, pai: pai)
    return {} if privado.status == :frases_fixas
    return { dono: privado.motivo } if privado.fica_com_o_dono?
    return { privado: privado.texto, material: privado.material } if decisao == 'price' && @care.price_reply.present?

    publico = escrever(FORMATO::PUBLICO, comentario: comentario, pai: pai)
    return { dono: publico.motivo } if publico.fica_com_o_dono?

    { privado: privado.texto, publico: publico.texto, material: (privado.material | publico.material) }
  end

  # { publico:, material: }, { dono: motivo } ou {} (a frase do dono, ou o preço que ele escreveu). O privado é só o botão
  # (#3440): a frase não pode dizer que o que a pessoa pediu já saiu.
  def so_a_frase(decisao, comentario, pai)
    return {} if decisao == 'price' && @care.price_reply.present?

    publico = escrever(FORMATO::PUBLICO_COM_BOTAO, comentario: comentario, pai: pai)
    return {} if publico.status == :frases_fixas

    publico.fica_com_o_dono? ? { dono: publico.motivo } : { publico: publico.texto, material: publico.material }
  end

  def rede
    @inbox&.channel_type == 'Channel::Instagram' ? 'instagram' : 'facebook'
  end

  # O privado escrito pela IA, se ele tem tudo o que a pessoa só usa se chegar igual; senão, a mensagem do dono.
  def com_o_que_nao_muda(texto)
    return texto if o_que_nao_muda.all? { |trecho| texto.include?(trecho) }

    Rails.logger.info("[comentarios_ia] mensagem do dono no lugar da escrita account=#{@care.account_id} care=#{@care.id}")
    @care.texto_do_privado
  end

  # O link, o e-mail e o valor com centavos da mensagem do dono: o pedaço sem espaço com um ponto no meio.
  def o_que_nao_muda
    @o_que_nao_muda ||= @care.texto_do_privado.split.map { |pedaco| sem_pontuacao(pedaco) }.select { |pedaco| pedaco.include?('.') }
  end

  def sem_pontuacao(pedaco)
    letras = pedaco.chars
    letras.shift while letras.any? && PONTUACAO.include?(letras.first)
    letras.pop while letras.any? && PONTUACAO.include?(letras.last)
    letras.join
  end

  # A regra de quem escreve é uma só, a da Porta (#2469): o motor e a tela de Agentes leem a mesma.
  def motivo_do_recuo
    @ensaio ? porta.motivo_da_caixa : porta.motivo
  end

  def agente
    @ensaio ? @ensaio[:agente] : porta.agente
  end

  def porta
    @porta ||= Crm::MetaAds::ComentariosIa::Porta.new(care: @care, inbox: @inbox)
  end

  def responder(formato, comentario, pai)
    # Na prévia o cuidado ainda não tem id: o código sai da conta, nunca o mesmo para todas.
    codigo = FORMATO.codigo(@care.id || "previa-#{@care.account_id}")
    resultado = Autonomia::Agents::Answerer.new(
      agent: agente, query: FORMATO.linha(dado(comentario, pai), codigo), retrieval_query: comentario.to_s,
      allow_web_search: false, trust_instruction: false, audience: :customer, delivery: nil, feature: FEATURE,
      contexto_do_turno: [FORMATO.regra_do_dado(codigo), do_dono(formato)].compact.join("\n\n"), formato: formato, care_id: @care.id
    ).answer
    raise Crm::MetaAds::ComentariosIa::Classificador::Indisponivel, 'writing_unavailable' if resultado.error.present?

    desfecho(resultado, formato, codigo)
  end

  def desfecho(resultado, formato, codigo)
    return com_o_dono('agent_handoff', formato, resultado.handoff[:reason].presence) if resultado.handoff[:should]

    texto = FORMATO.publicavel(resultado.reply, formato, codigo)
    return com_o_dono('reply_out_of_format', formato) if texto.nil?

    texto = com_o_que_nao_muda(texto) if formato == FORMATO::PRIVADO
    Resultado.new(status: :escrito, texto: texto, material: material_do_cuidado(resultado.used_knowledge))
  end

  # Dos trechos que a resposta usou, o nome dos arquivos que são só deste cuidado.
  def material_do_cuidado(usados)
    ids = Array(usados).filter_map { |usado| usado[:id] }
    return [] if ids.empty? || @care.id.nil?

    Autonomia::Agents::Source.where(care_id: @care.id, account_id: @care.account_id,
                                    id: Autonomia::Agents::KnowledgeEntry.where(id: ids).select(:source_id))
                             .order(:id).pluck(:reference).compact_blank.uniq
  end

  # Nunca mudo: o log diz por que ficou com o dono, só com ids (o motivo escrito pelo modelo não vai ao log).
  def com_o_dono(tipo, formato, motivo = nil)
    Rails.logger.info("[comentarios_ia] fica com o dono motivo=#{tipo} formato=#{formato} account=#{@care.account_id} care=#{@care.id}")
    Resultado.new(status: :fica_com_o_dono, motivo: motivo || tipo)
  end

  # O que é de terceiro (ou pode copiar texto de terceiro): o comentário, o de cima, a foto. A legenda é do dono, mas vai
  # junto, como contexto do post.
  def dado(comentario, pai)
    { comentario: comentario, comentario_de_cima: pai, legenda_do_post: @legenda, o_que_se_ve_na_foto: @foto }.compact
  end

  # O que o dono escreveu na tela: a ficha, a nota, o tom, o assunto em que a IA não toca e, no privado, a mensagem. Texto
  # do dono, nunca do comentário.
  def do_dono(formato)
    partes = [ficha, nota, (mensagem if formato == FORMATO::PRIVADO), tom, proibido, material_do_ensaio, @quem&.regra_no_comentario].compact
    return if partes.empty?

    "O QUE O DONO DO POST DISSE (vale como orientação dele): #{partes.join(' ')}"
  end

  def ficha
    oferta = @care.offer.to_h
    return if oferta['offer'].blank?

    ["O post oferece: #{oferta['offer']}.", oferta['price'].presence && "Preço: #{oferta['price']}.",
     oferta['how'].presence && "Como comprar: #{oferta['how']}."].compact.join(' ')
  end

  def nota
    "Nota do dono: #{@care.note}." if @care.note.present?
  end

  # Só no privado: em público, o link e o preço dela não saem.
  def mensagem
    return if @care.texto_do_privado.blank?

    "A mensagem que ele escreveu para quem recebe o privado: «#{@care.texto_do_privado}». É ela que a pessoa tem de receber: " \
      'entregue tudo o que ela oferece, com cada link, cupom, preço, prazo e contato copiado exatamente como está, sem tirar ' \
      'nem inventar nada. O que está nela você sabe. Adapte só a saudação e o jeito de falar ao que a pessoa comentou. ' \
      'Exceção à regra de quando não souber: quem pede o que a mensagem entrega e também pergunta algo que você não sabe ' \
      'recebe a mensagem mesmo assim, com should_handoff=false, e você diz com franqueza que não sabe confirmar essa parte, ' \
      'sem inventar nem prometer. Quem só pergunta o que você não sabe fica com o dono.'
  end

  def material_do_ensaio
    texto = @ensaio && @ensaio[:material].presence
    "O arquivo que o dono deixou para você saber: #{texto.first(Autonomia::Agents::Config::MAX_DOCUMENT_CHARS)}" if texto
  end

  def tom
    "Tom pedido pelo dono para todas as respostas: #{@care.tom}." if @care.tom.present?
  end

  # O Classificador já deixa com o dono o comentário sobre esse assunto (owner_topic). Aqui é a segunda trava: se ele
  # errar, o agente passa em vez de falar do assunto, inclusive em público.
  def proibido
    return if @care.assunto_proibido.blank?

    "Assunto em que o dono não quer resposta automática: #{@care.assunto_proibido}. Não fale disso. Se o comentário " \
      'tocar nesse assunto, mesmo pedindo também outra coisa, should_handoff=true, e o dono responde. Isto vem antes de ' \
      'qualquer outra regra.'
  end
end
