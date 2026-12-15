# O AVISO NO SINO DO AGENTE DE COTAÇÃO (#3719 PR 4, decisão 14): quem administra a conta fica sabendo, fora da página
# Cotação, de duas viradas do plano:
#
#   - ULTIMO_DIA  hoje é o último dia grátis e ninguém deu o OK (amanhã o agente pausa);
#   - PAUSA       o agente entrou em pausa porque os dias grátis acabaram sem o OK.
#
# Quem parou a cobrança escolheu a pausa: nem o último dia nem a pausa avisam (a pílula do menu continua mostrando).
#
# Um aviso por virada, uma vez: a marca no Redis (plano, situação e dia) segura a repetição de hora em hora, inclusive
# depois que a pessoa apaga o aviso. O da pausa toma o lugar do último dia (mesmo ator, o plano:
# `Notification::RemoveDuplicateNotificationJob`). A pausa só avisa no dia em que começou e no seguinte: uma conta que
# já estava em pausa quando este aviso entrou no ar não recebe aviso velho.
#
# Só no painel, sem e-mail nem push (`Autonomia::NotificacaoDoPlano`), e só para os administradores: aceitar e voltar
# é só deles (decisão 6). O aviso leva só a situação, o dia e o nome que a conta deu ao agente; nenhum dado de cliente.
# A Cotação suspensa pelo super admin não avisa: a página explica com quem falar, e quem resolve é a plataforma.
#
# A Prospecção (#3912 PR 4) avisa do mesmo jeito, com o tipo, o agente e a marca dela (`Autonomia::Prospecting::
# AvisoDoPlano`): o que muda de um para o outro são os métodos de classe abaixo de `avisar_todos`.
class Autonomia::Insurance::AvisoDoPlano
  TIPO = 'cotacao_plano'.freeze
  ULTIMO_DIA = 'ultimo_dia'.freeze
  PAUSA = 'pausa'.freeze
  MARCA_DURA = 3.days
  AGENTE = Autonomia::Insurance::Config::AGENTE
  GRATIS = Autonomia::Agents::Contratados::Gratis

  # A passada de hora em hora (Autonomia::Insurance::AvisoDoPlanoJob): os planos cobrados do Agente de Cotação.
  def self.avisar_todos(agora: Time.current)
    return unless no_ar?

    Autonomia::PlanoDeAgente.where(agente: agente, liberado: false).includes(:account).find_each do |plano|
      new(plano, agora: agora).avisar
    rescue StandardError => e
      Rails.logger.error("[#{marca}][aviso_do_plano] plano=#{plano.id} #{e.class}")
    end
  end

  def self.no_ar? = Autonomia::Insurance::Config.master_enabled?
  def self.agente = AGENTE
  def self.tipo = TIPO
  # O prefixo da marca no Redis e do log.
  def self.marca = 'cotacao'
  def self.bloqueada?(account) = Autonomia::Insurance::Config.bloqueada?(account)

  # -> o nome que a conta deu ao agente, que vai no texto do aviso.
  def self.nome_do_agente(account)
    Autonomia::PlanosDeAgente::NaConta.agente_do_modelo(account, AGENTE)&.name
  end

  def initialize(plano, agora: Time.current)
    @plano = plano
    @account = plano.account
    @agora = agora
  end

  # -> a situação avisada, ou nil quando não havia o que avisar.
  def avisar
    virada = virada_de_hoje
    return if virada.nil? || !primeira_vez?(virada)

    entregar(virada)
    virada['situacao']
  end

  private

  # -> { 'situacao', 'dia' } da virada de hoje, ou nil.
  def virada_de_hoje
    return unless @account.active?
    return if self.class.bloqueada?(@account)

    estado = GRATIS.estado(@account, self.class.agente, agora: @agora, plano: @plano)
    return ultimo_dia(estado) if estado.situacao == GRATIS::GRATIS

    pausa(estado) if estado.pausado?
  end

  def ultimo_dia(estado)
    return unless estado.ultimo_dia_gratis && estado.dias_restantes.zero? && estado.aceite.nil? && estado.parada.nil?

    { 'situacao' => ULTIMO_DIA, 'dia' => estado.ultimo_dia_gratis.iso8601 }
  end

  def pausa(estado)
    return if estado.parada || estado.ultimo_dia_gratis.nil? || estado.hoje.nil?

    desde = estado.ultimo_dia_gratis + 1
    return if (estado.hoje - desde).to_i > 1

    { 'situacao' => PAUSA, 'dia' => desde.iso8601 }
  end

  # A marca sai quando a entrega falha: a passada da hora seguinte tenta de novo. Quem já tinha recebido ganha o aviso
  # outra vez, e o `RemoveDuplicateNotificationJob` deixa só o último.
  def entregar(virada)
    meta = virada.merge('agente' => self.class.nome_do_agente(@account))
    @account.administrators.each do |pessoa|
      Notification.create!(notification_type: self.class.tipo, user: pessoa, account: @account, primary_actor: @plano, meta: meta)
    end
  rescue StandardError
    Redis::Alfred.delete(chave_da_marca(virada))
    raise
  end

  def primeira_vez?(virada)
    Redis::Alfred.set(chave_da_marca(virada), '1', nx: true, ex: MARCA_DURA.to_i)
  end

  def chave_da_marca(virada)
    "autonomia:#{self.class.marca}:aviso_do_plano:#{@plano.id}:#{virada['situacao']}:#{virada['dia']}"
  end
end
