# Cuidar dos comentários (#3306): como responderia um agente só de comentários que ainda não foi criado. A pessoa conta o
# que ele precisa saber e, antes de criar, vê respostas a perguntas do próprio post. Nada é gravado nem publicado: o agente
# vem montado em memória por quem chama, e o texto do arquivo vai junto, porque a base ainda não existe.
#
# - Lê até LIMITE comentários do post, como a Previa, e decide cada um pelo mesmo Classificador, no modo só no comentário.
# - Cada exemplo é uma pergunta que a IA responderia ali: `answer` é a resposta da Escrita, ou nil quando ela ficaria com o
#   dono (o agente não sabe, é o assunto que o dono quer responder ou, com `material: true`, é o pedido do que o post promete, que só
#   sai no privado, #4039). Para em EXEMPLOS.
# - Post sem pergunta: `do_post: false`, com as `perguntas` que a tela mandou no idioma dela, ditas como exemplo.
# - IA fora do ar: `status: 'ai_unavailable'`. Conta sem chave, ou com os agentes desligados: o motivo da Porta.
class Crm::MetaAds::ComentariosIa::Ensaio
  LIMITE = Crm::MetaAds::ComentariosIa::Previa::LIMITE
  EXEMPLOS = 2
  CLASSIFICADOR = Crm::MetaAds::ComentariosIa::Classificador
  RESPONDE_OU_DEIXA = [CLASSIFICADOR::NO_COMENTARIO, CLASSIFICADOR::DONO, CLASSIFICADOR::PEDIU_O_MATERIAL].freeze

  # agente: o Autonomia::Agents::Agent ainda não gravado, com a instrução. material: o texto do arquivo do dono, ou nil.
  def initialize(fonte:, agente:, material: nil, assunto_proibido: nil, perguntas: [])
    @fonte = fonte
    @agente = agente
    @material = material
    @care = Crm::MetaAdsCommentCare.new(account: agente.account, modes: [Crm::MetaAdsCommentCare::NO_COMENTARIO],
                                        assunto_proibido: assunto_proibido.to_s.strip.presence)
    @perguntas = perguntas
  end

  def call
    lido = @fonte.ler
    return { status: lido[:status] } unless lido[:status] == 'ready'
    return { status: motivo } if motivo

    exemplos = do_post(lido[:linhas].first(LIMITE))
    return { status: 'ready', do_post: true, exemplos: exemplos } if exemplos.any?

    { status: 'ready', do_post: false, exemplos: @perguntas.first(EXEMPLOS).map { |pergunta| respondida(pergunta, *@fonte.redes.first) } }
  rescue CLASSIFICADOR::Erro => e
    Rails.logger.warn("[comentarios_ia] ensaio account=#{@care.account_id} ia=#{e.code}")
    { status: 'ai_unavailable' }
  end

  private

  def motivo
    @motivo ||= escrita(*@fonte.redes.first).recuo
  end

  def do_post(linhas)
    linhas.each_with_object([]) do |linha, exemplos|
      break exemplos if exemplos.size == EXEMPLOS

      decisao = classificador(linha).decidir!(linha[:text])
      exemplos << exemplo(linha, decisao) if RESPONDE_OU_DEIXA.include?(decisao)
    end
  end

  def exemplo(linha, decisao)
    base = { author: linha[:author], text: linha[:text], network: linha[:network] }
    return base.merge(answer: nil) if decisao == CLASSIFICADOR::DONO
    return base.merge(answer: nil, material: true) if decisao == CLASSIFICADOR::PEDIU_O_MATERIAL

    base.merge(answer: resposta(linha[:text], linha[:network], linha))
  end

  def respondida(pergunta, network, rede)
    { text: pergunta, network: network, answer: resposta(pergunta, network, rede) }
  end

  def resposta(texto, network, rede)
    escrita(network, rede).textos(CLASSIFICADOR::NO_COMENTARIO, comentario: texto)[:publico]
  end

  # rede: { inbox_id:, post_id: }, a da Fonte ou a linha do comentário.
  def escrita(network, rede)
    Crm::MetaAds::ComentariosIa::Escrita.new(
      care: @care, inbox: Inbox.find_by(id: rede[:inbox_id], account_id: @care.account_id), legenda: legenda,
      foto: foto(network, rede), ensaio: { agente: @agente, material: @material }
    )
  end

  def classificador(linha)
    CLASSIFICADOR.new(care: @care, legenda: legenda, foto: foto(linha[:network], linha), tela: true)
  end

  def foto(network, rede)
    Crm::MetaAds::ComentariosIa::Foto.texto_para_ia(@care.account, network, rede[:post_id])
  end

  # Lida na Meta uma vez.
  def legenda
    return @legenda if defined?(@legenda)

    @legenda = @fonte.legenda
  end
end
