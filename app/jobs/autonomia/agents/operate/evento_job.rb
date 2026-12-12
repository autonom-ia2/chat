# O TURNO DA LIA ACIONADO POR UM EVENTO DA COTAÇÃO (PR C). Quem dispara é `Tools::Evento.disparar`, que já
# adquiriu o slot da execução; aqui o evento vira palavra, e a palavra é do modelo.
#
# A ORDEM, antes de falar (cada espera é um reagendamento curto, com teto):
#   - a cadeia de entrega humanizada do turno que abriu a execução (`Tools::CadeiaDoTurno`), até
#     `MAX_PUBLISH_DEFERRALS`: falar no meio da frase que a Lia ainda está "digitando" embaralha a conversa;
#   - no evento de FECHO, a palavra do evento de começo e os arquivos aceitos que ainda não são mensagem (o
#     comparativo adiado; `depois_de` traz o que o encerramento adiou sem conseguir registrar o aceite), até
#     `MAX_DEPENDENCY_DEFERRALS`: a conclusão sai depois do PDF, e o desfecho não passa na frente do "estou
#     cuidando".
#
# FALHA DO TURNO (IA falhou, resposta vazia): UMA nova tentativa, com espera. Falhou de novo: o atendente é
# avisado pela notificação do Chatwoot (`bot_handoff!`) e por uma NOTA PRIVADA com o evento. O SINAL DE SILÊNCIO
# não é falha: é a Lia decidindo não falar (a pessoa se despediu, por exemplo). Só a nota privada, sem escalar
# (revisão da chat#588).
# Conversa com humano no comando, ou agente que deixou de poder falar: o modelo não roda, só a nota privada.
# Nunca frase pronta ao cliente.
#
# O AVISO DO PDF TARDIO (`Evento::TARDIO`) É CORTESIA: a equipe já tem a nota de que o arquivo chegou. Quando ele não
# pode sair (humano no comando, silêncio, IA que falhou duas vezes) fica só no log, sem nota e sem passar a conversa.
#
# NA LIGAÇÃO DE VOZ (#3642 A1): enquanto a agente de voz está na ligação desta conversa (Voz::NaLigacao), o evento espera,
# como o agente de texto espera (Operate::Responder): duas falas ao mesmo tempo, uma por voz e outra por escrito,
# confundem o cliente. Espera em passos de ESPERA_DA_LIGACAO, com o teto MAX_NA_LIGACAO; acabou a ligação, segue a ordem.
#
# Execução MORTA (supersedida por um pedido novo, descartada, barrada pelo gate da conta) não aciona turno: o
# cliente já está noutro pedido.
class Autonomia::Agents::Operate::EventoJob < ApplicationJob
  queue_as :medium

  AsyncConfig = ::Autonomia::Agents::Tools::AsyncConfig
  # A espera antes da segunda tentativa: a falha de IA mais comum aqui é passageira (limite de taxa, timeout).
  ESPERA_DA_NOVA_TENTATIVA = 30.seconds
  TENTATIVAS = 2
  # A conclusão sem o arquivo sai com a marca de `valores_guardados` (`sem_o_arquivo`): o retry, ou o começo
  # atrasado, precisa reconhecer as duas marcas (revisão da chat#588).
  MARCAS_DO_TIPO = {
    'concluida' => %w[concluida valores_guardados],
    'encerrada_por_prazo' => %w[encerrada_por_prazo valores_guardados]
  }.freeze
  # Os desfechos cujo fato afirma o comparativo na conversa (`sem_o_arquivo`).
  COM_O_ARQUIVO = %w[concluida encerrada_por_prazo].freeze
  ESPERA_DA_LIGACAO = 10.seconds
  # 15 minutos de ligação: a que dura mais que isso não segura o evento para sempre.
  MAX_NA_LIGACAO = 90

  def perform(run_id, tipo, adiamentos = 0, tentativa = 0, depois_de = [], na_ligacao = 0) # rubocop:disable Metrics/ParameterLists
    run = ::Autonomia::Agents::ToolRun.find_by(id: run_id)
    return if run.blank?

    evento = ::Autonomia::Agents::Tools::Evento.new(run: run, tipo: tipo)
    motivo = sem_turno(evento)
    return anotar(run, tipo, motivo) if motivo

    conversation = run.conversation
    passo = { adiamentos: adiamentos.to_i, tentativa: tentativa.to_i, depois_de: Array(depois_de).map(&:to_s),
              na_ligacao: na_ligacao.to_i }
    return if esperou?(evento, conversation, passo)
    return anotar(run, tipo, 'comeco_superado') if comeco_superado?(evento, conversation)
    return anotar(run, tipo, 'ja_publicado') if ja_falou?(run, tipo, conversation)

    falar(sem_o_arquivo(evento, conversation, passo), conversation, passo)
  end

  private

  def ja_falou?(run, tipo, conversation)
    MARCAS_DO_TIPO.fetch(tipo.to_s, [tipo.to_s]).any? do |marca|
      ::Autonomia::Agents::Tools::Evento.new(run: run, tipo: marca).publicado?(conversation)
    end
  end

  # -> por que este evento não aciona turno nenhum, ou nil.
  def sem_turno(evento)
    return 'tipo_desconhecido' unless evento.valido?
    return 'execucao_morta' if evento.run.dead?

    'sem_conversa' if evento.run.conversation.blank?
  end

  def falar(evento, conversation, passo)
    agent_inbox = vinculo(evento.run, conversation)
    return notar(evento, 'inelegivel') if agent_inbox.nil?

    resultado = ::Autonomia::Agents::Operate::ResponderAoEvento.new(conversation: conversation, agent_inbox: agent_inbox,
                                                                    evento: evento).perform
    return anotar(evento.run, evento.tipo, 'falou') if resultado.status == :replied
    return notar(evento, 'inelegivel') if resultado.error == 'nao_elegivel'
    return notar(evento, 'silencio') if resultado.error == 'sinal'

    tentar_de_novo_ou_escalar(evento, agent_inbox, passo, resultado.error)
  end

  def tentar_de_novo_ou_escalar(evento, agent_inbox, passo, motivo)
    if passo[:tentativa] + 1 < TENTATIVAS
      anotar(evento.run, evento.tipo, "nova_tentativa causa=#{motivo.presence || '-'}")
      return reagendar(evento, passo.merge(tentativa: passo[:tentativa] + 1), ESPERA_DA_NOVA_TENTATIVA)
    end

    return anotar(evento.run, evento.tipo, "desistiu causa=#{motivo.presence || '-'}") if evento.tardio?

    anotar(evento.run, evento.tipo, "escalado causa=#{motivo.presence || '-'}")
    aviso(evento).escalar(agent_inbox)
  end

  # A nota ao atendente de que a IA não falou. O aviso do PDF tardio fica só no log (ver o cabeçalho).
  def notar(evento, motivo)
    return anotar(evento.run, evento.tipo, motivo) if evento.tardio?

    aviso(evento).notar(motivo)
  end

  # O vínculo que pode falar AGORA: o contrato inteiro do atendimento (sem responsável, agente ligado e ativo,
  # allowlist) e o MESMO vínculo que aceitou a execução. nil em qualquer outro caso.
  def vinculo(run, conversation)
    # A pausa ou o bloqueio de depois do pedido não cala o desfecho dele (#3719, decisão 16).
    agent_inbox = ::Autonomia::Agents::Operate.eligible_agent_inbox(conversation.reload, iniciado_em: run.created_at)
    return nil if agent_inbox.nil? || agent_inbox.autonomia_agent_id != run.autonomia_agent_id
    return nil if run.agent_inbox_id.present? && run.agent_inbox_id != agent_inbox.id

    agent_inbox
  end

  def esperar?(evento, conversation, passo)
    adiamentos = passo[:adiamentos]
    cadeia_aberta = adiamentos < AsyncConfig::MAX_PUBLISH_DEFERRALS && ::Autonomia::Agents::Tools::CadeiaDoTurno.aberta?(evento.run, conversation)
    return true if cadeia_aberta || turno_do_cliente_em_curso?(evento, conversation, adiamentos)
    return false if evento.comeco? || adiamentos >= AsyncConfig::MAX_DEPENDENCY_DEFERRALS

    comeco_sem_palavra?(evento.run, conversation) || arquivo_a_caminho?(evento.run, conversation, passo[:depois_de])
  end

  # #1430: O RESULTADO DA CONSULTA HTTP NÃO ATRAVESSA O TURNO DO CLIENTE. O turno que desistiu da consulta ainda está
  # postando o "estou consultando", ou a pessoa escreveu de novo e o agente está respondendo (`Operate::TurnoEmCurso`,
  # a marca que a própria flag da consulta liga, com ou sem `agente_so_informa`): o evento espera esse turno terminar,
  # com o teto da dependência. Só nos eventos da consulta e nos de depois do fecho (#3478), que chegam a qualquer hora;
  # onde a marca não é ligada (conta sem essas flags), a espera não age, e o aviso conta só com a cadeia do turno.
  def turno_do_cliente_em_curso?(evento, conversation, adiamentos)
    (evento.consulta? || evento.depois_do_fecho?) && adiamentos < AsyncConfig::MAX_DEPENDENCY_DEFERRALS &&
      ::Autonomia::Agents::Operate::TurnoEmCurso.em_curso?(conversation.id)
  end

  # O "ESTOU CUIDANDO" DEPOIS DO RESULTADO NÃO SAI (revisão da chat#588). O começo que atrasou (nova tentativa,
  # fila) não fala se o desfecho já falou ou se algum arquivo aceito já chegou à conversa. Só DISPARADO não basta:
  # o fecho espera a palavra do começo (`comeco_sem_palavra?`), e os dois esperariam um pelo outro.
  def comeco_superado?(evento, conversation)
    evento.comeco? && resultado_na_conversa?(evento.run, conversation)
  end

  def resultado_na_conversa?(run, conversation)
    fecho = run.handle.to_h[::Autonomia::Agents::Tools::Evento::FECHO_KEY].presence
    return true if fecho && ja_falou?(run, fecho, conversation)

    aceitos(run).any? { |token| ::Autonomia::Agents::Tools::EntregaPublicada.para(conversation, token).present? }
  end

  # O COMPARATIVO QUE NÃO CHEGOU NÃO É AFIRMADO (revisão da chat#588). Estourado o teto de espera com o arquivo
  # ainda ausente, a conclusão fala como resultado guardado: a Lia não diz "o PDF acima" sem PDF nenhum.
  # Vale também para o fim pelo prazo (23/09/2026), cujo fato afirma o comparativo na conversa (`COM_O_ARQUIVO`).
  def sem_o_arquivo(evento, conversation, passo)
    return evento unless COM_O_ARQUIVO.include?(evento.tipo) && arquivo_a_caminho?(evento.run, conversation, passo[:depois_de])

    ::Autonomia::Agents::Tools::Evento.new(run: evento.run, tipo: 'valores_guardados')
  end

  def aceitos(run)
    Array(run.handle.to_h[::Autonomia::Agents::Tools::EntregaAceita::CHAVE]).map(&:to_s)
  end

  # O evento de começo foi disparado e ainda não tem mensagem (pública ou a nota ao atendente).
  def comeco_sem_palavra?(run, conversation)
    return false if run.handle.to_h[::Autonomia::Agents::Tools::Evento::COMECO_KEY].blank?
    return false if resultado_na_conversa?(run, conversation)

    !::Autonomia::Agents::Tools::Evento.new(run: run, tipo: ::Autonomia::Agents::Tools::Evento::COMECO).publicado?(conversation)
  end

  # Algum arquivo que o publicador aceitou (a lista do aceite, `Tools::EntregaAceita`, e o que veio em
  # `depois_de`) ainda não é mensagem.
  def arquivo_a_caminho?(run, conversation, depois_de)
    (aceitos(run) | depois_de).any? do |token|
      ::Autonomia::Agents::Tools::EntregaPublicada.para(conversation, token).nil?
    end
  end

  # A ligação de voz em curso, ou o que o evento espera antes de falar (`esperar?`): reagenda. -> true quando reagendou.
  def esperou?(evento, conversation, passo)
    if na_ligacao?(conversation, passo)
      esperar_a_ligacao(evento, passo)
    elsif esperar?(evento, conversation, passo)
      adiar(evento, passo)
    else
      return false
    end
    true
  end

  def na_ligacao?(conversation, passo)
    passo[:na_ligacao] < MAX_NA_LIGACAO && ::Autonomia::Agents::Voz::NaLigacao.segura?(conversation)
  end

  def esperar_a_ligacao(evento, passo)
    anotar(evento.run, evento.tipo, 'espera_a_ligacao') if passo[:na_ligacao].zero?
    reagendar(evento, passo.merge(na_ligacao: passo[:na_ligacao] + 1), ESPERA_DA_LIGACAO)
  end

  def adiar(evento, passo)
    reagendar(evento, passo.merge(adiamentos: passo[:adiamentos] + 1), AsyncConfig::PUBLISH_DEFER_SECONDS.seconds)
  end

  def reagendar(evento, passo, espera)
    self.class.set(wait: espera).perform_later(evento.run.id, evento.tipo, passo[:adiamentos], passo[:tentativa], passo[:depois_de],
                                               passo[:na_ligacao])
  end

  def aviso(evento)
    ::Autonomia::Agents::Operate::AvisoAoAtendente.new(evento: evento)
  end

  # Só ids e rótulos de lista fechada: nada do que o cliente escreveu, nada do que o modelo respondeu.
  def anotar(run, tipo, desfecho)
    Rails.logger.info("[autonomia][evento] run=#{run.id} tipo=#{tipo} #{desfecho}")
    nil
  end
end
