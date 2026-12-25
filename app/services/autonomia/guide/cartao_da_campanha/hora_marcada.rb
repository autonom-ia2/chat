# A hora que o cartão da campanha mostrou, conferida no toque (#4085). A plataforma aceita hora passada e manda na hora:
# quem leu "às 10h" e só tocou às 10h20 mandaria para todo mundo sem querer. Aí nada sai, e o cartão pergunta de novo:
# outra hora ou agora.
#
# Vale só para o cartão que mostrou uma hora futura (`descricao['marcada']`): o que já dizia "agora" segue como está.
class Autonomia::Guide::CartaoDaCampanha::HoraMarcada
  CAMPO = 'scheduled_at'.freeze
  ENTRE_DISPAROS = 5.minutes.to_i

  # `acao`: a do turno, como foi proposta.
  def initialize(acao)
    @acao = acao.to_h
    @descricao = @acao['descricao'].to_h
    @marcada = @descricao['marcada'].to_h
  end

  def passou? = @marcada['ate'].present? && Time.zone.parse(@marcada['ate']).past?

  # A mesma ação, com os dois caminhos no lugar do "Sim".
  def com_a_pergunta
    conserto = { 'falta' => "#{texto(:falta)} #{@marcada['depois']}", 'rotulo' => texto(:rotulo), 'pedido' => @marcada['pedido'],
                 'nao' => @marcada['nao'], 'mesmo_assim' => texto(:mesmo_assim), 'sem_a_frase' => @marcada['sem_a_frase'],
                 'agora' => true }.compact
    com(@descricao.merge('conserto' => conserto))
  end

  # A mesma ação, depois de "Mandar agora": o que o cartão e a memória do Guia dizem dela deixa de falar na hora velha.
  # `agora`: a hora que foi no pedido. Se o servidor cair, é por ela que se acha a campanha (`gravada?`).
  def como_agora(agora)
    detalhe = @descricao['detalhe'].to_s.lines(chomp: true).reject { |linha| linha == @marcada['linha'] }.join("\n").presence
    novo = { 'detalhe' => detalhe, 'marcada' => @marcada.merge('mandada_as' => agora) }
    com(@descricao.except('conserto', 'alcance', 'volta').merge(@marcada.slice('frase', 'campanha')).merge(novo))
  end

  def mandou_agora? = @marcada['mandada_as'].present?

  # O servidor caiu depois de "Mandar agora": a campanha está na conta, com a hora daquele toque? Sem ela, fica a dúvida, e
  # nada é mandado outra vez.
  def gravada?(account)
    return false unless mandou_agora?

    campanhas(account).any? { |lista| lista.exists?(scheduled_at: Time.zone.parse(@marcada['mandada_as'])) }
  end

  # O disparo das campanhas roda a cada 5 minutos, em todos os canais (`config/schedule.yml`). O que vale é o horário
  # de envio da conta na hora desse disparo, e só nas campanhas que o esperam. Conta da hora do toque: depois de uma queda, a
  # pessoa pode voltar quando a campanha já saiu, e aí é nil.
  def feita(account)
    disparo = Time.zone.at((Time.zone.parse(@marcada['mandada_as']).to_f / ENTRE_DISPAROS).ceil * ENTRE_DISPAROS)
    sai = @marcada['espera_o_horario'] ? no_horario(account, disparo) : disparo
    return if (sai + ENTRE_DISPAROS).past?

    texto(sai > disparo ? :feita_no_horario : :feita)
  end

  # Os dados do pedido com a hora de agora no lugar da que passou, onde quer que ela esteja no corpo.
  def dados_de_agora(dados, agora) = dados.merge(corpo: trocar(dados[:corpo].to_h, agora))

  private

  def com(descricao) = @acao.merge('descricao' => descricao)

  def no_horario(account, disparo)
    fuso = ::Crm::Timezone::Resolver.new(account: account).zone_or_default
    ::Autonomia::RitmoDeEnvio::Config.da(account).proximo_horario(disparo, fuso)
  end

  # Onde a campanha deste pedido está: a que ele muda ou agenda, ou a nova com o mesmo nome, na mesma caixa. A que alguém já
  # cancelou ou que falhou não conta: ela não vai sair.
  def campanhas(account)
    id = @acao.dig('dados', 'caminho', 'id')
    return [::EmailCampaign.where.not(status: %i[canceled failed]).where(account_id: account.id, id: id)] if @acao['nome'].end_with?('/schedule')
    return [account.campaigns.where(display_id: id)] if id

    corpo = @acao.dig('dados', 'corpo').to_h
    corpo = corpo['campaign'] if corpo['campaign'].is_a?(Hash)
    nome = corpo['title'].to_s
    [account.campaigns, account.whatsapp_api_campaigns.where.not(status: %i[cancelled failed])]
      .map { |lista| lista.where(title: [nome, nome.strip], inbox_id: corpo['inbox_id']) }
  end

  def trocar(corpo, agora)
    corpo.to_h do |campo, valor|
      next [campo, agora] if campo.to_s == CAMPO

      [campo, valor.is_a?(Hash) ? trocar(valor, agora) : valor]
    end
  end

  def texto(chave) = I18n.t("autonomia.guide.campanha.conserto.hora.#{chave}")
end
