# C6 (#3606): a agente de IA atendeu a ligação de um cliente que já está com uma pessoa da equipe (a dona da conversa).
# A dona recebe uma nota privada que a menciona (sino, push e e-mail pela preferência dela: Autonomia::Automacao::Nota),
# com o que o cliente quis e o que ficou combinado (Waha::Ligacoes::Resumo). O cliente nunca vê a nota.
#
# Uma por ligação, escrita sob a trava da linha junto com a marca. Sai quando o resumo fica pronto ou para (ResumoJob).
# A garantia (NotaParaADonaJob, GARANTIA depois de a agente atender) escreve sem o resumo se nada saiu até lá: a dona
# nunca fica sem saber da ligação.
class Waha::Ligacoes::NotaParaADona
  MARCA = 'nota_da_dona'.freeze
  # A dona da conversa quando a agente atendeu (Ia::Atendimento#atender).
  DONA = 'dona_no_toque'.freeze
  GARANTIA = 15.minutes
  # A gravação chega alguns segundos depois do fim e pede o resumo (Waha::Ligacoes::Gravacao).
  ESPERA_DA_GRAVACAO = 10.minutes

  def self.agendar(call)
    Waha::Ligacoes::NotaParaADonaJob.set(wait: GARANTIA).perform_later(call.id) if dona_id(call)
  end

  # A dona é a de quando a agente atendeu, e não quem está com a conversa agora: depois da ligação a conversa pode ter
  # passado para outra pessoa (o turno de depois da ligação ou a passagem por falha).
  # A ligação atendida antes desta marca existir tem a dona só na promessa do toque (Ia::Decisao#prometer).
  def self.dona_id(call)
    meta = call.meta.to_h
    meta.key?(DONA) ? meta[DONA] : meta.dig(Waha::Ligacoes::Ia::Decisao::PROMESSA, 'dona_id')
  end

  # A dona, se ainda recebe a menção (administradora da conta ou da caixa: Messages::MentionService); nil senão. Sem ela,
  # quem cuida do que ficou da ligação é a equipe (Voz::DepoisDaLigacaoJob).
  def self.dona(call)
    id = dona_id(call)
    return if id.nil?
    return unless call.inbox.members.exists?(id: id) || call.account.administrators.exists?(id: id)

    call.account.users.find_by(id: id)
  end

  def self.escrever(call)
    new(call).escrever
  end

  # O resumo ainda vem: sendo feito agora, ou a ligação gravada acabou há pouco e ele ainda não começou. A garantia espera
  # por ele em vez de escrever "o resumo não ficou pronto" um minuto antes de ele ficar pronto. O resumo que não começou
  # até ESPERA_DA_GRAVACAO depois do fim se perdeu: a garantia escreve sem ele.
  def self.resumo_a_caminho?(call)
    estado = Waha::Ligacoes::Resumo.estado(call)
    return !Waha::Ligacoes::Resumo.preso?(call) if estado == 'fazendo'
    return false if estado.present? || Waha::Ligacoes::Gravacao.estado(call) == 'nao_gravada'

    acabou_ha_pouco?(call)
  end

  def self.acabou_ha_pouco?(call)
    call.started_at.present? && call.started_at + call.duration_seconds.to_i.seconds > ESPERA_DA_GRAVACAO.ago
  end

  def initialize(call)
    @call = call
  end

  # true quando escreveu agora; false quando não cabe (sem dona, não foi a agente) ou já escreveu.
  def escrever
    dona = self.class.dona(@call)
    return false if dona.nil? || @call.meta.to_h[Waha::Ligacoes::Ia::Atendimento::MARCA].blank?

    @call.with_lock do
      next false if @call.meta.to_h[MARCA]

      Autonomia::Automacao::Nota.criar(conversa: @call.conversation, texto: texto, pessoas: [dona], marca: { MARCA => @call.id })
      @call.update!(meta: @call.meta.merge(MARCA => Time.zone.now.to_i))
      true
    end
  end

  private

  def texto
    resumo = @call.meta.to_h[Waha::Ligacoes::Resumo::CHAVE].to_h
    linhas = [traduzir('atendeu', agente: agente, cliente: cliente, duracao: duracao)]
    if resumo['estado'] == 'pronto'
      linhas << traduzir('quis', texto: resumo['quis']) if resumo['quis'].present?
      linhas << traduzir('combinado', texto: resumo['combinado']) if resumo['combinado'].present?
    else
      # Sem o resumo, o combinado que a agente registrou ao encerrar (Voz::Ferramentas::COMBINADO) ainda vai.
      combinado = @call.meta.to_h[Autonomia::Agents::Voz::Ferramentas::COMBINADO]
      linhas << traduzir('combinado', texto: combinado) if combinado.present?
      linhas << traduzir('sem_resumo')
    end
    linhas.join("\n")
  end

  def agente
    Autonomia::Agents::Agent.find_by(id: @call.meta.to_h[Waha::Ligacoes::Ia::Atendimento::MARCA])&.name || traduzir('agente')
  end

  def cliente
    @call.contact&.name.presence || traduzir('cliente')
  end

  def duracao
    segundos = @call.duration_seconds.to_i
    segundos < 60 ? traduzir('segundos', n: segundos) : traduzir('minutos', n: (segundos / 60.0).round)
  end

  def traduzir(chave, **valores)
    I18n.with_locale(@call.account.locale) { I18n.t("autonomia.voz.nota_para_a_dona.#{chave}", **valores) }
  end
end
