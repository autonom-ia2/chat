# A agente do GPT-Live esperando o backend das ferramentas (#3759, a ligação 6 da porta oficial). No Live, quem chama a
# ferramenta é um backend (Voz::SessaoLive::APOIO): a agente delega, diz "vou ver aqui" e espera a resposta dele, que
# pede as ferramentas ou responde. Antes, a Ponte não sabia dessa espera: na ligação 6 o backend nunca respondeu, a linha
# ficou 15 s calada, o vigia do silêncio perguntou "você ainda está aí?" e a agente inventou que "a seguradora ainda está
# respondendo". Aqui:
#
# 1. Da delegação até o backend responder, a espera entra no vigia da espera da ferramenta (EsperaDaFerramenta), com as
#    mesmas falas: a linha nunca fica mais de ~6 s calada, e o silêncio da linha não conta como cliente calado. Quando o
#    backend pede ferramentas, a espera passa a ser a delas; devolvidas as saídas, o backend segue e a espera volta.
# 2. O backend falhou (`response.failed`, ou a configuração recusada) ou não respondeu até o PRAZO: a agente recebe
#    NAO_RESPONDEU, diz a verdade ao cliente e promete por escrito. O que ficou sem fazer vai ao registro da ligação
#    (NAO_FEITA), e o turno de depois (Voz::DepoisDaLigacao) faz por escrito, com as ferramentas do texto.
# 3. A vez é da agente e ela não age (#3759, a ligação 9): ela pediu a confirmação, o "pode sim" do cliente caiu no meio
#    da fala, ela terminou com "vou cotar, fica comigo" sem delegar e, com o "tá bom" dele, ficou calada; a linha esperou
#    o vigia do silêncio, que perguntou se o CLIENTE ouvia. No Live, quem delega é o modelo, e a Ponte só vê o estado:
#    o cliente terminou de falar há VEZ_DA_AGENTE s, a agente não falou nem delegou desde então e nada está com o
#    backend. Aí a agente recebe A_VEZ_E_SUA, uma vez por fala do cliente. Na prova, só o estado como dado não bastou
#    (ela inventou que "a seguradora está respondendo"); com o que fazer em cada caso, ela delegou.
# 4. O cliente corrige um dado enquanto o backend cota (#3848): a agente delega de novo com a primeira delegação ainda
#    aberta. O backend responde uma de cada vez, e cada resposta traz o id da sua. A Ponte guarda as abertas, na ordem:
#    a resposta da primeira abre a espera da segunda em vez de fechar, e a fila vai à Ligacao. Com outra delegação na
#    fila, o comparativo em PDF que fica pronto é segurado (Voz::CartoesNaLigacao): se a próxima cotação corrige a
#    anterior, vai só a nova; se a fila esvazia sem outra cotação, ou a agente desiste do backend, ele sai na hora.
module Waha::Ligacoes::Ia::EsperaDoApoio
  # Em provas (12/12/2026, a delegação inteira da agente contratada), o backend respondeu em 1 a 2,5 s.
  PRAZO = 20
  # Contados do fim da fala do cliente, que já sai PAUSA_DO_CLIENTE (1,5 s) depois da última palavra dele: a linha fica
  # ~4 s calada antes do aviso, e a agente responde dentro dos ~6 s.
  VEZ_DA_AGENTE = 2.5
  # DA, 13/12: sem pedir confirmação ao cliente e sem inventar andamento.
  A_VEZ_E_SUA = 'Aviso do sistema, não é fala do cliente: o cliente terminou de falar e está esperando você. Nenhum ' \
                'pedido seu está com o backend agora: nada está sendo cotado, consultado nem enviado. Se você disse ' \
                'que ia fazer algo, ou que já estava fazendo, delegue agora ao backend, sem pedir confirmação ao ' \
                'cliente, e diga só uma frase curta de espera. Se ele corrigiu um dado do que você pediu, delegue de ' \
                'novo com o dado certo. Se não, responda ao que ele disse. Não diga nenhum resultado nem que alguém ' \
                'está vendo, e não fale em sistema.'.freeze
  # O que ficou sem fazer na ligação, no formato dos resultados tardios (EsperaDaFerramenta::TARDIOS).
  NAO_FEITA = { 'ferramenta' => 'consulta_da_ligacao', 'estado' => 'nao_feita' }.freeze
  # O backend que não respondeu a tempo (DA, 12/12): pede desculpa pela espera, lembra a promessa em vez de anunciá-la de
  # novo, tira do cliente o "pedir de novo" e não promete prazo.
  NAO_RESPONDEU = 'Isso não vai sair a tempo nesta ligação. Não diga nenhum resultado, não diga que ainda está saindo e não ' \
                  'diga que está esperando alguém. Em até duas frases curtas, com as suas palavras: se o cliente já estava ' \
                  'esperando, peça desculpa pela espera; diga que manda isso por escrito aqui no WhatsApp depois da ligação ' \
                  '(se você já tinha falado isso, lembre em vez de anunciar de novo) e que ele não precisa fazer nada nem ' \
                  'pedir de novo; e pergunte se pode ajudar em mais alguma coisa. Se ele pedir isso de novo nesta ligação, ' \
                  'não tente ver de novo: diga, com outras palavras, que vai junto na mensagem. ' \
                  "#{Waha::Ligacoes::Ia::EsperaDaFerramenta::Falas::SEM_JARGAO}".freeze

  # Um pedido de que a agente desistiu, com o que fica para depois da ligação.
  Abandonado = Struct.new(:tardios, :pode_voltar, keyword_init: true)

  # A espera do backend, com o que o vigia da espera usa de uma ferramenta pendente. `nas_ferramentas`: o backend pediu
  # ferramentas e espera as saídas; a espera é delas (EsperaDaFerramenta) até a Ponte devolver todas.
  # `escritas`: as ferramentas que escrevem (Bound#escreve?, a emissão) que o backend rodou nesta espera.
  Espera = Struct.new(:desde, :janela, :janela_avisada, :lembretes, :nas_ferramentas, :escritas, keyword_init: true) do
    def self.comecar(desde)
      new(desde: desde, janela: Waha::Ligacoes::Ia::EsperaDaFerramenta::JANELA, janela_avisada: false, lembretes: 0,
          nas_ferramentas: false, escritas: [])
    end

    def falas = Waha::Ligacoes::Ia::EsperaDaFerramenta::Falas

    def retomar(agora)
      self.nas_ferramentas = false
      self.desde = agora
    end
  end

  private

  # A agente delegou. Só o GPT-Live delega: no motor que chama a ferramenta direto, nada aqui acontece. Com a
  # configuração do backend já recusada, ele não vai responder: a agente diz a verdade na hora. `delegacao`: o id dela.
  def delegou(delegacao = nil)
    delegacoes << delegacao
    Rails.logger.info("[voz] delegou ao backend call=#{@call_id} na_fila=#{delegacoes.size}")
    @agente_agiu_em = relogio
    @espera_do_apoio ||= Espera.comecar(relogio)
    avisar_a_fila
    desistir_do_apoio(pode_voltar: false) if @apoio_recusado
  end

  # O backend pediu ferramentas: enquanto elas rodam, a espera é delas.
  def apoio_pediu_ferramentas
    @espera_do_apoio&.nas_ferramentas = true
  end

  # A ferramenta que escreve, pedida pelo backend, entra na espera: se ele não terminar, o pedido pode já ter entrado.
  def comecar(chamada)
    super.tap do |pendente|
      next unless @espera_do_apoio && pendente.escreve

      @espera_do_apoio.escritas << chamada[:nome]
      gravar_o_devido
    end
  end

  # Devolvidas as saídas, o backend segue (EventosDaVoz#seguir_o_apoio). Se a resposta final dele já chegou nesse meio
  # tempo (apoio_voltou), não há mais o que esperar.
  def voltar_ao_apoio
    @espera_do_apoio&.retomar(relogio)
  end

  # A resposta final do backend: a agente tem o que dizer. Sem outra delegação aberta, é a resposta atrasada do pedido de
  # que a agente desistiu (o backend lento): foi atendido na ligação, e o turno de depois não refaz. Com outra aberta, é a
  # resposta dela, e o pedido abandonado continua para depois. Com outra delegação ainda na fila (#3848), começa a espera
  # da próxima, sem herdar as escritas nem os avisos da que terminou: a escrita feita não vira "incerta" se a próxima
  # passar do prazo.
  def apoio_voltou(delegacao = nil)
    Rails.logger.info("[voz] backend respondeu call=#{@call_id}")
    @agente_agiu_em = relogio
    tirar_o_atrasado if @espera_do_apoio.nil?
    tirar_da_fila(delegacao)
    @espera_do_apoio = (Espera.comecar(relogio) if @espera_do_apoio && delegacoes.present?)
    gravar_o_devido
  end

  # A resposta atrasada é do último pedido abandonado por prazo (o backend responde um de cada vez); o que falhou não
  # volta mais, e os outros abandonados continuam.
  def tirar_o_atrasado
    indice = abandonados.rindex(&:pode_voltar)
    abandonados.delete_at(indice) if indice
  end

  # O backend falhou, ou a configuração dele foi recusada (`:recusada`). Só desiste de uma espera que existe (a falha
  # repetida não repete a fala); a recusa vale também para as delegações que vierem.
  def apoio_falhou(motivo = nil)
    Rails.logger.warn("[voz] backend das ferramentas falhou call=#{@call_id} motivo=#{motivo || 'resposta'}")
    @apoio_recusado = true if motivo == :recusada
    return desistir_do_apoio(pode_voltar: false) if @espera_do_apoio

    delegacoes.clear
    avisar_a_fila
  end

  # `pode_voltar`: abandonado por prazo, o backend ainda pode responder (tirar_o_atrasado). A fila esvazia: nada mais é
  # esperado nesta ligação, e o comparativo segurado sai.
  def desistir_do_apoio(pode_voltar:)
    abandonados << Abandonado.new(tardios: tardios_de(@espera_do_apoio), pode_voltar: pode_voltar)
    @espera_do_apoio = nil
    delegacoes.clear
    avisar_a_fila
    @ultima_atividade = relogio
    para_a_voz { |voz| voz.orientar(NAO_RESPONDEU) }
  end

  def esperas = esperando_o_apoio? ? [*super, @espera_do_apoio] : super

  def esperando_o_apoio? = @espera_do_apoio.present? && !@espera_do_apoio.nas_ferramentas

  # Passado o PRAZO, a agente para de esperar, mas não fala por cima de ninguém: com a linha ocupada, fica para a
  # próxima volta do vigia.
  def lembrar_a_espera
    lembrar_a_vez
    if esperando_o_apoio? && relogio - @espera_do_apoio.desde > PRAZO && !linha_ocupada?
      Rails.logger.warn("[voz] backend das ferramentas sem resposta call=#{@call_id} prazo=#{PRAZO}")
      desistir_do_apoio(pode_voltar: true)
    end
    super
  end

  # A vez da agente (3, no alto). Só no GPT-Live, em que a agente delega; a linha ocupada (o cliente voltou a falar, a
  # agente fala) ou um pedido no sistema já é ação.
  def lembrar_a_vez
    return unless vez_da_agente_parada? && @ligacao.live?

    Rails.logger.info("[voz] a vez é da agente call=#{@call_id}")
    @avisou_a_vez_em = relogio
    para_a_voz { |voz| voz.orientar(A_VEZ_E_SUA) }
  end

  def vez_da_agente_parada?
    return false if @cliente_parou_em.nil? || linha_ocupada? || esperando_o_sistema? || @espera_do_apoio
    return false if [@agente_agiu_em, @avisou_a_vez_em].compact.any? { |momento| momento >= @cliente_parou_em }

    relogio - @cliente_parou_em >= VEZ_DA_AGENTE
  end

  def abandonados
    @abandonados ||= []
  end

  # As delegações abertas, na ordem em que a agente delegou (o id de cada uma; nil sem id).
  def delegacoes
    @delegacoes ||= []
  end

  # A resposta de uma delegação que não está na fila (a atrasada, depois da desistência) não tira outra.
  def tirar_da_fila(delegacao)
    indice = delegacao ? delegacoes.index(delegacao) : (0 if delegacoes.present?)
    delegacoes.delete_at(indice) if indice
    avisar_a_fila
  end

  # A Ligacao sabe quantos pedidos da agente estão com o backend (#3848). Quando a fila teve mais de um e esvaziou, o
  # comparativo que ficou segurado sai.
  def avisar_a_fila
    @ligacao&.pedidos_na_fila = delegacoes.size
    gravar_o_devido
    @fila_cheia = true if delegacoes.size > 1
    return unless @fila_cheia && delegacoes.empty?

    @fila_cheia = false
    fora_do_laco { @ligacao.soltar_comparativo }
  rescue StandardError => e
    Rails.logger.warn("[voz] comparativo segurado não saiu call=#{@call_id} #{e.class}")
  end

  # O que a agente deve ao cliente por causa do backend vai ao registro da ligação, a cada mudança (#3759, deploy sem
  # perda): o pedido aberto (ou, com uma escrita já rodada, a escrita incerta) e os abandonados que ela prometeu por
  # escrito. Se o processo morrer, a varredura (SemPonte) sabe o que ficou devendo (Ligacao#o_que_ficou_no_meio).
  def gravar_o_devido
    devido = devido_ao_cliente
    return if @ligacao.nil? || @devido_gravado == devido

    @devido_gravado = devido
    fora_do_laco { @ligacao.devido_do_apoio!(devido) }
  rescue StandardError => e
    Rails.logger.warn("[voz] o devido do backend não foi gravado call=#{@call_id} #{e.class}")
  end

  # Como no fim da ligação (tardios_do_apoio), mas com o pedido aberto mesmo antes da janela: o processo que morre não
  # chega ao fim, e a ligação cai com o pedido no meio. A espera existe enquanto há delegação aberta (a delegação sem id
  # entra na fila como nil).
  def devido_ao_cliente
    aberto = @espera_do_apoio ? tardios_de(@espera_do_apoio) : []
    (abandonados.flat_map(&:tardios) + aberto).uniq
  end

  # O pedido abandonado. Com uma ferramenta que escreve já rodada, ele pode ter entrado: fica "incerta" (a equipe confere,
  # nada roda de novo). Sem ela, fica para o turno de depois fazer por escrito.
  def tardios_de(espera)
    return [NAO_FEITA] if espera.nil? || espera.escritas.empty?

    espera.escritas.map { |nome| { 'ferramenta' => nome, 'estado' => 'incerta' } }
  end

  # No fim da ligação, o que a agente prometeu por escrito e não entregou: os pedidos abandonados, e a espera que passou da
  # janela (a fala da janela diz que chega por escrito). A espera curta que a ligação cortou (a despedida delegada, o
  # cliente que desligou logo) não vira pedido.
  def tardios_do_apoio
    aberta = esperando_o_apoio? && @espera_do_apoio.janela_avisada ? tardios_de(@espera_do_apoio) : []
    (abandonados.flat_map(&:tardios) + aberta).uniq
  end
end
