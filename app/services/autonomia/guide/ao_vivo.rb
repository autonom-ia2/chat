# O que o Guia está fazendo e o que já escreveu, na tela de quem perguntou, enquanto ele ainda trabalha (#4083).
#
# Sai pelo cabo do painel, no canal da própria pessoa (`user.pubsub_token`, como o Construtor), e fica também no Redis
# do pedido (`Pedido.anotar_andamento`) para a tela que está sem cabo achar na busca dela. NUNCA em
# `RoomChannel.account_user_stream`: qualquer mensagem ali derruba a conexão da pessoa.
#
# Evento `guide.pedido.andamento`, com `account_id`, `pedido_id`, `rodada` e:
# - `fala`: o que ele escreveu para a pessoa ao usar uma ferramenta ("Vou olhar as vendas perdidas deste mês");
#   fica à vista até a próxima fala ou até a resposta (#4082);
# - `etapa` (e `sobre`, o recurso lido): o que ele COMEÇOU a fazer;
# - `feitos`: o que já ficou pronto na conta neste pedido, os mais novos primeiro (#4082);
# - `de` e `texto`: um pedaço novo do texto e a posição dele, contada como o JavaScript conta. Rodada nova recomeça;
# - `fim`: a resposta final está pronta, e quem escuta busca. Ela não vem por aqui.
#
# O texto daqui é provisório: quem manda é a resposta final. Falha aqui nunca derruba o turno.
class Autonomia::Guide::AoVivo
  EVENTO = 'guide.pedido.andamento'.freeze
  # A cada quanto tempo o texto sai pelo cabo e vai para o Redis, em segundos.
  LOTE = 0.12
  GUARDAR = 0.5
  # Depois de usar uma ferramenta, o modelo volta a pensar com o que ela trouxe.
  JUNTANDO = 'juntando'.freeze
  # Quantos dos feitos a tela mostra pelo nome, e até onde vai cada frase.
  FEITOS_A_VISTA = 3
  MAX_FEITO = 160

  class << self
    # O resultado já está gravado: nada daqui pode desfazer isso.
    def avisar_fim(pedido_id, dono)
      publicar(User.where(id: dono['user_id']).pick(:pubsub_token),
               'account_id' => dono['account_id'], 'pedido_id' => pedido_id, 'fim' => true)
    rescue StandardError => e
      Rails.logger.warn("[autonomia][guide][ao_vivo] fim pedido=#{pedido_id} #{e.class}")
    end

    def publicar(token, dados)
      ActionCable.server.broadcast(token, { event: EVENTO, data: dados }) if token.present?
    rescue ::Crm::Ai::ResponsesClient::AttemptTimeout
      # O relógio da ida ao modelo tocou bem aqui: é dela, não nosso.
      raise
    rescue StandardError => e
      Rails.logger.warn("[autonomia][guide][ao_vivo] pedido=#{dados['pedido_id']} #{e.class}")
    end
  end

  def initialize(pedido_id:, account:, user:, registro: nil)
    @pedido_id = pedido_id
    @token = user&.pubsub_token
    @fixos = { 'account_id' => account.id, 'pedido_id' => pedido_id }
    @registro = registro
    @rodada = ::Autonomia::Guide::Pedido.rodada_de_partida(pedido_id)
    recomecar
  end

  # Uma ida ao modelo saiu: o texto dela começa do zero. Se é a mesma ida repetida (a rede caiu), o que a pessoa já
  # estava lendo fica na tela até o texto novo chegar.
  def nova_rodada
    @rodada += 1
    @falou = false
    recomecar
    return publicar({}) unless @usou_ferramenta

    etapa(JUNTANDO)
    @usou_ferramenta = false
  end

  # `comentario`: o que o modelo diz antes de usar uma ferramenta. Não é a resposta: aparece no lugar do passo, não no texto.
  def nova_mensagem(comentario: false)
    recomecar
    @comentario = comentario
  end

  def ferramenta(nome)
    @leitor_da_fala = ::Autonomia::Guide::RespostaNoJson.new(::Autonomia::Guide::FalaNaFerramenta::CAMPO)
    @frase = +''
    etapa(nome)
  end

  # Os campos da ferramenta, enquanto o modelo os escreve: a frase é o primeiro, e sai antes de um pedido comprido terminar.
  def argumentos(pedaco)
    return if @falou || @leitor_da_fala.nil?

    @frase << @leitor_da_fala.ler(pedaco)
    dizer(::Autonomia::Guide::FalaNaFerramenta.limpa(@frase)) if @leitor_da_fala.fim?
  end

  # A frase que veio com a ferramenta (`FalaNaFerramenta`). Uma por ida: as chamadas que saem juntas são o mesmo passo.
  def dizer(frase)
    return if frase.blank? || @falou

    @falou = true
    @fala = frase
    @registro&.marcar(:primeira_fala)
    guardar('fala' => @fala)
    publicar('fala' => @fala)
  end

  # O texto cru do modelo (JSON): daqui sai só o que a pessoa lê.
  def texto(pedaco)
    return comentar(pedaco) if @comentario

    novo = @leitor.ler(pedaco)
    @espera << novo
    @registro&.marcar(:primeira_palavra) if novo.present?
    descarregar if @espera.present? && (@leitor.fim? || passou?(@enviado_em, LOTE))
  end

  # O passo que COMEÇOU. `sobre`: o recurso que ele está lendo, para a tela dizer "Lendo as conversas…".
  def etapa(nome, sobre: nil)
    @usou_ferramenta = true
    @registro&.marcar(:primeira_etapa)
    recomecar
    dados = { 'etapa' => nome.to_s.first(::Autonomia::Guide::Pedido::MAX_ETAPA), 'sobre' => sobre, 'fala' => @fala }.compact
    return if dados == @ultima_etapa

    @ultima_etapa = dados
    guardar(dados)
    publicar(dados)
  end

  # O que já ficou pronto: num trabalho de vários minutos, a pessoa vê que ele anda. `frases`: todas, na ordem em que saíram.
  def feitos(frases)
    return if frases.empty?

    @feitos = { 'total' => frases.size, 'ultimos' => frases.last(FEITOS_A_VISTA).reverse.map { |frase| frase.truncate(MAX_FEITO) } }
    guardar(@ultima_etapa.to_h)
    publicar('feitos' => @feitos)
  end

  private

  def recomecar
    @leitor = ::Autonomia::Guide::RespostaNoJson.new
    @escrito = +''
    @espera = +''
    @posicao = 0
    @comentario = false
  end

  # Sai inteira, assim que ele termina a frase: ela é curta, e em pedaços o leitor de tela a repetiria.
  def comentar(pedaco)
    return if @leitor.fim?

    @espera << @leitor.ler(pedaco)
    return unless @leitor.fim? && @espera.present?

    frase = @espera
    @espera = +''
    dizer(frase)
  end

  def descarregar
    dados = { 'de' => @posicao, 'texto' => @espera }
    @escrito << @espera
    @posicao += @espera.encode(Encoding::UTF_16LE).bytesize / 2
    @espera = +''
    @enviado_em = agora
    @ultima_etapa = nil
    publicar(dados)
    guardar('texto' => @escrito) if @leitor.fim? || passou?(@guardado_em, GUARDAR)
  end

  def publicar(dados) = self.class.publicar(@token, @fixos.merge('rodada' => @rodada, **dados))

  def guardar(dados)
    @guardado_em = agora
    ::Autonomia::Guide::Pedido.anotar_andamento(@pedido_id, { 'rodada' => @rodada, 'feitos' => @feitos, **dados }.compact)
  end

  def passou?(desde, segundos) = desde.nil? || agora - desde >= segundos

  def agora = Process.clock_gettime(Process::CLOCK_MONOTONIC)
end
