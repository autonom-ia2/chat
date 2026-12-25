# O cartão de confirmação da campanha (#4085): um item por linha, na ordem em que a pessoa confere antes de mandar para
# muita gente: nome, canal, para quem, quando e a mensagem que o cliente lê. Sem isto o cartão dizia só o nome e
# "e mais 2 ajustes", e na campanha que já existe podia mostrar o nome de outra.
#
# Só lê. Nada daqui é gravado: a campanha nova é montada em memória, com os campos que a plataforma aceita.
class Autonomia::Guide::CartaoDaCampanha
  LEITORES = {
    'POST campaigns' => :DaConta,
    'PATCH campaigns/:id' => :DaConta,
    'PUT campaigns/:id' => :DaConta,
    'DELETE campaigns/:id' => :DaConta,
    'POST campaign_journey/campaign_pauses/:id/resume' => :DaPausa,
    'POST campaign_journey/campaigns' => :DaJornada,
    'POST whatsapp_api_campaigns' => :DoWhatsappApi,
    'POST whatsapp_api_campaigns/:id/resume' => :DoWhatsappApi,
    'POST whatsapp_api_campaigns/:id/cancel' => :DoWhatsappApi,
    'POST email_campaigns/campaigns/:id/send_now' => :DoEmail,
    'POST email_campaigns/campaigns/:id/schedule' => :DoEmail,
    'POST email_campaigns/campaigns/:id/resume' => :DoEmail,
    'POST email_campaigns/campaigns/:id/cancel' => :DoEmail,
    'DELETE email_campaigns/campaigns/:id' => :DoEmail
  }.freeze
  # Quem não alcança as campanhas não lê o conteúdo delas pelo cartão.
  CHAVE = 'campaign_view'.freeze

  # nil quando a ação não é de campanha, a pessoa não alcança as campanhas ou a campanha não é desta conta.
  def self.para(account:, account_user:, acao:, caminho:, valores:)
    leitor = LEITORES[acao.to_s]
    return unless leitor && account_user&.permission_granted?(CHAVE)

    lida = const_get(leitor).new(account: account, acao: acao.to_s, id: caminho['id'], valores: valores)
    new(lida, account_user) if lida.existe?
  end

  def initialize(lida, account_user)
    @lida = lida
    @account_user = account_user
  end

  # O que muda no resto do cartão: a frase com quantas pessoas, o dia e a hora, se dá para cancelar e, faltando algo, o
  # que falta e o botão que leva ao conserto no lugar do "Sim". `campanha` é o nome que a frase com o número não diz: a
  # memória do Guia guarda os dois (`Memorias::Linha`).
  def decisao
    { frase: frase, campanha: (@lida.nome if frase && pessoas), alcance: alcance, volta: @lida.volta, conserto: conserto, marcada: marcada,
      mensagens: (mensagens_na_tela if mensagem),
      vencida: (true if @lida.envia? && @lida.vencida?) }.compact
  end

  # As linhas, já com o rótulo. O que não deu para saber não vira linha, e o que a frase já diz não se repete.
  def linhas
    return rotuladas(cabecalho) if !@lida.envia? || falta_o_publico?

    rotuladas(cabecalho.merge(quando: (@lida.quando unless frase), assina: @lida.assina))
  end

  # A mensagem vem separada, como o cliente a recebe, com o assunto do e-mail na frente. Com duas versões, as duas e quem recebe qual.
  def mensagem
    return if !@lida.envia? || falta_o_publico?

    [("\n#{@lida.divisao}" if duas_versoes?), *com_titulo(assuntos.compact_blank), *textos].compact_blank.join("\n").presence
  end

  # Os campos do pedido que as linhas já contam; o resto continua aparecendo como em qualquer ação.
  delegate :contados, to: :@lida

  private

  def cabecalho
    { nome: (@lida.nome unless frase && pessoas.nil?), canal: @lida.canal, para_quem: (para_quem unless frase && para_quem == pessoas) }
  end

  def para_quem = (@para_quem ||= @lida.para_quem)

  # Só quando a campanha sabe para quem ia e ninguém foi escolhido: não há o que conferir antes disso.
  def falta_o_publico? = @lida.envia? && @lida.pede_publico? && para_quem.blank?

  def falta_a_mensagem?
    return if !@lida.envia? || !@lida.pede_mensagem? || espera_o_publico?

    @lida.incompleta? || textos.any? { |texto| texto.include?(rotulo(:falta_preencher)) }
  end

  def espera_o_publico? = @lida.publico_antes_da_mensagem? && ninguem_hoje?

  # Público escolhido, mas ninguém nele receberia.
  def ninguem_hoje? = @lida.manda? && para_quem.present? && @lida.vazio?

  # "até 312 pessoas", ou nil. Só depois de ler o público.
  def pessoas = (@lida.pessoas if para_quem)

  def frase = @lida.frase(pessoas)

  # Ao mudar e ao retomar, a frase é a de quem entendeu o pedido e não traz o número: ele vai junto do botão.
  def alcance = (@lida.alcance if pessoas && frase.nil? && conserto.nil?)

  # A hora que este cartão mostra, para conferir no toque (`HoraMarcada`), e o que ele passa a dizer se ela já tiver passado.
  def marcada
    return unless @lida.envia? && @lida.muda_a_hora? && @lida.marcada

    { ate: @lida.marcada.iso8601, depois: rotulo("conserto.hora.#{se_mandar_agora}"), sem_a_frase: sem_a_frase,
      pedido: outra_hora, nao: (rotulo('conserto.hora.nao') unless @lida.ja_marcada?), espera_o_horario: @lida.espera_o_horario?,
      frase: @lida.frase_de_agora(pessoas), campanha: (@lida.nome if pessoas), linha: rotuladas(quando: @lida.quando).first,
      nome: @lida.nome, pessoas: pessoas }.compact
  end

  def se_mandar_agora = @lida.para_no_meio? ? 'para_no_meio' : 'sem_volta'

  # O que o cartão diz quando a frase com a quantidade não está à vista.
  def sem_a_frase = (I18n.t("autonomia.guide.campanha.conserto.hora.sem_a_frase.#{se_mandar_agora}", pessoas: pessoas) if pessoas)

  # Com quantas pessoas: duas campanhas podem ter o mesmo nome.
  def outra_hora
    pedido = pessoas ? 'pedido_com_pessoas' : 'pedido'
    I18n.t("autonomia.guide.campanha.conserto.hora.#{pedido}", nome: @lida.nome, pessoas: pessoas)
  end

  def conserto
    return falta(:publico, :falta_o_publico) if falta_o_publico?
    return @lida.conserto_da_caixa(@account_user) || hoje_ninguem if @lida.manda? && @lida.falta_a_caixa?
    return falta(:mensagem, :falta_a_mensagem) if falta_a_mensagem?

    hoje_ninguem if ninguem_hoje?
  end

  def hoje_ninguem = falta(:publico, :hoje_ninguem).merge(mesmo_assim).compact

  # Com hora marcada, a etiqueta ainda pode ganhar gente até lá: dá para deixar marcada. O e-mail e o público salvo
  # sem ninguém a plataforma recusa.
  def mesmo_assim = { mesmo_assim: (rotulo('conserto.publico.mesmo_assim') if @lida.por_etiqueta? && @lida.marcada) }

  def falta(qual, frase)
    { falta: rotulo(frase), rotulo: rotulo("conserto.#{qual}.rotulo"), pedido: rotulo("conserto.#{qual}.pedido") }
  end

  def duas_versoes? = @lida.segunda.present? || @lida.outro_assunto.present?

  def textos
    @textos ||= com_titulo(mensagens)
  end

  def mensagens
    primeira = @lida.segunda.present? ? :versao_1 : @lida.titulo_da_mensagem
    itens = { versao_2: @lida.segunda, nas_24h: @lida.texto_livre }
    { primeira => @lida.mensagem }.merge(itens).compact_blank
  end

  # Para o cartão destacar o que o cliente recebe; o texto inteiro continua no detalhe (`mensagem`).
  def mensagens_na_tela = assuntos.compact_blank.merge(mensagens).map { |titulo, conteudo| { titulo: rotulo(titulo), texto: conteudo } }

  def com_titulo(itens) = itens.map { |titulo, conteudo| "\n#{rotulo(titulo)}:\n#{conteudo}" }

  def assuntos
    return { assunto: @lida.assunto } if @lida.outro_assunto.blank?

    { assunto_1: @lida.assunto, assunto_2: @lida.outro_assunto }
  end

  def rotuladas(itens) = itens.compact_blank.map { |item, valor| "#{rotulo(item)}: #{valor}" }
  def rotulo(item) = I18n.t("autonomia.guide.campanha.#{item}")
end
