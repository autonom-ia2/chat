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
                 'nao' => @marcada['nao'], 'mesmo_assim' => texto(:mesmo_assim), 'agora' => true }.compact
    com(@descricao.merge('conserto' => conserto))
  end

  # A mesma ação, depois de "Mandar agora": o que o cartão e a memória do Guia dizem dela deixa de falar na hora velha.
  def como_agora
    detalhe = @descricao['detalhe'].to_s.lines(chomp: true).reject { |linha| linha == @marcada['linha'] }.join("\n").presence
    com(@descricao.except('conserto', 'alcance', 'volta').merge(@marcada.slice('frase', 'campanha')).merge('detalhe' => detalhe))
  end

  # O disparo das campanhas roda a cada 5 minutos, em todos os canais (`config/schedule.yml`). O que vale é o horário
  # de envio da conta na hora desse disparo, e só nas campanhas que o esperam.
  def feita(account)
    return texto(:feita) unless @marcada['espera_o_horario']

    disparo = Time.zone.at((Time.current.to_f / ENTRE_DISPAROS).ceil * ENTRE_DISPAROS)
    fuso = ::Crm::Timezone::Resolver.new(account: account).zone_or_default
    abre = ::Autonomia::RitmoDeEnvio::Config.da(account).proximo_horario(disparo, fuso)
    texto(abre > disparo ? :feita_no_horario : :feita)
  end

  # Os dados do pedido com a hora de agora no lugar da que passou, onde quer que ela esteja no corpo.
  def dados_de_agora(dados) = dados.merge(corpo: trocar(dados[:corpo].to_h))

  private

  def com(descricao) = @acao.merge('descricao' => descricao)

  def trocar(corpo)
    corpo.to_h do |campo, valor|
      next [campo, Time.current.iso8601] if campo.to_s == CAMPO

      [campo, valor.is_a?(Hash) ? trocar(valor) : valor]
    end
  end

  def texto(chave) = I18n.t("autonomia.guide.campanha.conserto.hora.#{chave}")
end
