# Um pedaço da revisão (#3158, B8b): até 10 conversas ou 20 s, e o `RevisaoJob` se reenfileira para o próximo.
#
# O estado mora no banco: cada conversa lida avança `posicao` e grava o motivo (`Revisao#avancar!`, em SQL e só de
# onde a revisão está), e o que morrer no meio é retomado pelo `RevisoesVigiaJob` de onde parou, sem ler de novo. A
# pessoa parou (escrevendo no Guia, #3143): o avanço não grava e o lote para.
#
# A permissão é conferida de novo a cada lote, com a pessoa dona da revisão: quem perdeu a caixa entre a escolha e a
# leitura não recebe o motivo nem o link daquela conversa. Ela conta como "não abriu", como a conversa apagada.
#
# Conversa que não abre (apagada, sem acesso, sem mensagem legível, IA sem resposta) conta em `falhas` e a revisão
# segue. Sem chave de IA, ou com 5 falhas seguidas da IA, a revisão inteira para como `falhou`, com o motivo. As
# falhas seguidas ficam na revisão (`falhas_seguidas`), e não no lote: com a IA lenta, cada lote lê uma conversa só.
class Autonomia::Guide::Revisoes::Lote
  CONTINUAR = :continuar
  FIM = :fim
  POR_LOTE = 10
  TEMPO = 20.seconds
  FALHAS_SEGUIDAS = 5
  REVISAO = ::Autonomia::Guide::Revisao
  SEMAFORO = ::Autonomia::Guide::Revisoes::Semaforo

  def initialize(revisao)
    @revisao = revisao
    @revisor = ::Autonomia::Guide::Revisoes::Revisor.new(revisao)
    @seguidas = revisao.falhas_seguidas
    # O revisor soma o custo do lote; cada avanço grava só a diferença desde o último.
    @custo_gravado = 0.0
  end

  def rodar
    impedimento = impedida_por
    return falhar(impedimento) && FIM if impedimento

    inicio = Time.current
    POR_LOTE.times do
      parada = passo
      return parada if parada
      break if Time.current - inicio > TEMPO
    end
    @revisao.proximo_id.nil? ? terminar : CONTINUAR
  rescue ::Autonomia::Guide::Revisoes::Revisor::SemChave
    falhar('sem_chave')
    FIM
  end

  private

  # Uma conversa. -> FIM quando a revisão acabou, parou ou outra cadeia avançou; CONTINUAR quando perdeu a vaga
  # (o job espera outra); nil para seguir.
  def passo
    return FIM unless @revisao.status == REVISAO::RODANDO
    return terminar if @revisao.proximo_id.nil?
    # A vaga vence em 3 min; um lote com IA lenta passa disso. Renovar a cada conversa.
    return CONTINUAR unless SEMAFORO.entrar(@revisao)
    return FIM unless ler(@revisao.proximo_id)
    return nil if @seguidas < FALHAS_SEGUIDAS
    # A quinta falha foi a última conversa da vez: não há de onde continuar, a revisão terminou com as que abriram.
    return terminar if @revisao.proximo_id.nil?

    falhar('ia')
    FIM
  end

  # A cada lote: a dona ainda está na conta e a Autonomia da conta segue ligada. Cada conversa é uma chamada paga,
  # e o acesso de quem saiu da conta não pode seguir lendo. -> o motivo da parada, ou nil.
  def impedida_por
    return 'sem_acesso' unless dona_na_conta?

    'desligada' unless ::Autonomia::Agents::Config.enabled?(@revisao.account)
  end

  def dona_na_conta?
    AccountUser.exists?(account_id: @revisao.account_id, user_id: @revisao.user_id)
  end

  # -> o que `avancar` devolveu: false quando a revisão parou ou outra cadeia já avançou.
  def ler(conversa_id)
    conversa = permitidas.find_by(id: conversa_id)
    leitor = conversa && ::Autonomia::Guide::Revisoes::Leitor.new(conversa)
    return avancar(nil) if leitor.nil? || leitor.vazia?

    # nil: a conversa ficou sem texto entre a conferência e a leitura.
    resultado = @revisor.revisar(conversa) { segurar_a_vaga }&.merge('conversa_id' => conversa.id, 'numero' => conversa.display_id)
    @seguidas = 0
    avancar(resultado)
  rescue ::Autonomia::Guide::Revisoes::Revisor::Falhou => e
    Rails.logger.warn("[autonomia][guide][revisao] revisao=#{@revisao.id} conversa=#{conversa_id} #{e.message}")
    @seguidas += 1
    avancar(nil)
  rescue ::Autonomia::Guide::Revisoes::Revisor::Interrompida
    # Não avança a revisão parada, mas guarda o gasto das partes já lidas.
    avancar(nil)
  end

  # Antes de cada áudio e de cada parte de uma conversa: a vaga vence em 3 minutos, e o vigia retoma o que ficou sem batimento.
  # -> false quando a pessoa parou ou apagou a revisão: aí a conversa não segue.
  def segurar_a_vaga
    rodando = REVISAO.where(id: @revisao.id, status: REVISAO::RODANDO).update_all(batimento_em: Time.current) == 1 # rubocop:disable Rails/SkipsModelValidations
    SEMAFORO.entrar(@revisao) if rodando
    rodando
  end

  def avancar(resultado)
    custo = @revisor.custo - @custo_gravado
    @custo_gravado = @revisor.custo
    @revisao.avancar!(resultado, custo: custo, falhas_seguidas: @seguidas)
  end

  def permitidas
    @permitidas ||= Conversations::PermissionFilterService.new(
      @revisao.account.conversations, @revisao.user, @revisao.account, for_reading: true
    ).perform
  end

  def terminar
    conclusao = ::Autonomia::Guide::Revisoes::Conclusao.new(@revisao)
    REVISAO.transaction { @revisao.mudar!(REVISAO::RODANDO, REVISAO::CONCLUIDA) && conclusao.abrir }
    conclusao.responder
    FIM
  end

  # -> true, para `falhar(...) && FIM`.
  def falhar(motivo)
    @revisao.mudar!(REVISAO::RODANDO, REVISAO::FALHOU, motivo: motivo)
    true
  end
end
