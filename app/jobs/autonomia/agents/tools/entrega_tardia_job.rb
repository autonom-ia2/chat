# O ARQUIVO QUE NÃO SAIU NO FECHO E AINDA PODE SAIR (#3478).
#
# A cotação fecha com os preços guardados e sem o comparativo quando o gerador de PDF do portal falha na hora do
# fecho: o cliente ouve "os valores estão comigo" e fica sem o arquivo. Em chat#585 o mesmo PDF saiu quando
# pedido de novo minutos depois, e em 07/12/2026 três de doze cotações da semana fecharam assim. Este job pede
# o arquivo de novo, espaçado e com teto, e o publica na conversa quando sai.
#
# QUEM DECIDE O QUE VALE ENTREGAR É A FERRAMENTA (`reentrega_tardia?`, `entregas_tardias`), como no
# encerramento. ANTES DE CHAMAR O PORTAL o job confere o que o motor confere antes de cada passada
# (`AsyncRunJob#stop?`): execução morta (supersedida, descartada ou barrada), agente sumido, vínculo que não está
# mais autorizado (kill-switch da conta, agente desligado, allowlist) ou que mudou de dono. E o pedido mais novo do
# mesmo bem: o cliente que corrigiu o pedido depois do fecho não recebe o PDF dos dados antigos. O publicador ainda
# reconfere a autorização sob o lock (`AutorizacaoDaExecucao`).
#
# O ARQUIVO SAI SEM LEGENDA, como o comparativo do fecho, e depois dele a Lia fala, num turno de evento
# (`Evento::TARDIO`): a pessoa sabe que é a cotação que pediu. A EQUIPE FICA SABENDO DO DESFECHO, numa nota
# interna: o arquivo chegou (não precisa mandar; com uma pessoa no comando, o que dizer ao cliente), ou não saiu (a
# última tentativa falhou, ou o vínculo deixou de estar autorizado), com o caminho para mandar. A identidade
# de cada comparativo tardio vai à linha antes de publicar, e é por ela que uma segunda execução não pede outro PDF
# nem dispara outra fala.
class Autonomia::Agents::Tools::EntregaTardiaJob < ApplicationJob
  queue_as :medium

  # As esperas ENTRE as tentativas, encadeadas: a primeira 5 min depois do fecho, a segunda aos 15, a terceira aos
  # 45. Depois de quase uma hora o cliente já seguiu em frente.
  ESPERAS = [5.minutes, 10.minutes, 30.minutes].freeze
  # A nota à equipe com o desfecho do PDF tardio (`NotaInterna`, uma por execução).
  MARCA_DA_NOTA = 'pdf_tardio'.freeze

  # Agenda a tentativa `tentativa` (0 é a primeira). Passou do teto, não agenda nada.
  def self.agendar(run, tentativa = 0)
    espera = ESPERAS[tentativa]
    return if espera.nil?

    set(wait: espera).perform_later(run.id, tentativa)
  end

  def perform(run_id, tentativa = 0)
    run = run_a_entregar(run_id)
    ferramenta = montar(run)
    return if ferramenta.nil?

    handle = run.handle.to_h.except(*::Autonomia::Agents::Tools::AsyncRunJob::MARCAS)
    # O retry do job que caiu depois do aceite: o arquivo já está lá, falta a fala e a nota (as duas idempotentes).
    return chegou(run, ferramenta) if ferramenta.entrega_tardia_feita?(handle)
    return unless ferramenta.reentrega_tardia?(handle)
    # O vínculo não está mais autorizado (kill-switch, agente desligado, allowlist) ou mudou de dono: não manda, e a
    # equipe sabe. Pessoa no comando NÃO para a entrega (#313, `authorized_agent_inbox`): o arquivo vira nota interna
    # para ela (`AsyncPublisher`), e a nota do `chegou` diz o que fazer com ele.
    return avisar_a_equipe(run, ferramenta, :nao_saiu_sem_ia) unless vinculo_autorizado?(run)

    aceitas = Array(ferramenta.entregas_tardias(handle)).count { |entrega| publicar(run, entrega) }
    aceitas.zero? ? nao_saiu(run, ferramenta, tentativa) : chegou(run, ferramenta)
  end

  private

  # A execução que ainda pede a entrega: existe, não morreu, tem agente e não há pedido mais novo do mesmo bem.
  def run_a_entregar(run_id)
    run = ::Autonomia::Agents::ToolRun.find_by(id: run_id)
    run unless run.blank? || run.dead? || run.agent.blank? || pedido_mais_novo?(run)
  end

  # O arquivo não chega mudo: a Lia fala depois de ele virar mensagem (`EventoJob`), e a equipe sabe que não precisa
  # mandar.
  # O ARQUIVO QUE FICOU COMO NOTA INTERNA (pessoa no comando na hora de publicar, #313) não teve fala nem "chegou": a
  # nota diz à pessoa que ele é dela para mandar. Decide pela mensagem (`entrega_tardia_publica?`).
  def chegou(run, ferramenta)
    handle = run.reload.handle.to_h.except(*::Autonomia::Agents::Tools::AsyncRunJob::MARCAS)
    return avisar_a_equipe(run, ferramenta, :chegou_com_atendente) unless ferramenta.entrega_tardia_publica?(handle)

    ::Autonomia::Agents::Tools::Evento.disparar(run, ::Autonomia::Agents::Tools::Evento::TARDIO)
    avisar_a_equipe(run, ferramenta, :chegou)
  end

  # O portal não gerou, ou gerou e o arquivo não baixou: tenta de novo na próxima espera. Na última, a Lia, que
  # prometeu o arquivo no fecho, manda as opções em texto (`Evento::SEM_ARQUIVO`), e a equipe fica sabendo.
  def nao_saiu(run, ferramenta, tentativa)
    return self.class.agendar(run, tentativa + 1) if ESPERAS[tentativa + 1]

    ::Autonomia::Agents::Tools::Evento.disparar(run, ::Autonomia::Agents::Tools::Evento::SEM_ARQUIVO)
    avisar_a_equipe(run, ferramenta, :nao_saiu)
  end

  # A nota do fecho disse que a plataforma ia tentar; esta diz o desfecho (`nota_da_entrega_tardia`).
  def avisar_a_equipe(run, ferramenta, estado)
    ::Autonomia::Agents::Tools::NotaInterna.postar(run, ferramenta.nota_da_entrega_tardia(estado), marca: "#{run.id}:#{MARCA_DA_NOTA}")
  end

  # O vínculo autorizado nesta conversa (`authorized_agent_inbox`, o contrato do assíncrono) é o mesmo que aceitou a
  # execução. A pausa ou o bloqueio de depois do pedido não corta a entrega (#3719, decisão 16).
  def vinculo_autorizado?(run)
    vinculo = ::Autonomia::Agents::Operate.authorized_agent_inbox(run.conversation, iniciado_em: run.created_at)
    vinculo.present? && (run.agent_inbox_id.blank? || run.agent_inbox_id == vinculo.id)
  end

  # Há execução mais nova da mesma ferramenta para o mesmo bem nesta conversa? Descartada ou barrada não conta: nunca
  # virou pedido (turno que morreu, gate da conta), e calar o PDF por ela deixaria o cliente sem arquivo.
  def pedido_mais_novo?(run)
    ::Autonomia::Agents::ToolRun.for_conversation(run.conversation_id).where(slug: run.slug, faixa: run.faixa)
                                .where('id > ?', run.id).where.not(status: %w[discarded blocked]).exists?
  end

  # -> a ferramenta da execução, ou nil (sem execução a entregar, ou ferramenta que não existe mais).
  def montar(run)
    native = run && ::Autonomia::Agents::Tools::Registry.find(run.slug)
    native&.new(agent: run.agent, params: run.arguments, run: run)
  end

  # Publica SEM esperar a cadeia do turno (a daquele turno morreu há muito), como o varredor, e registra o aceite
  # na linha. -> a entrega foi aceita?
  def publicar(run, entrega)
    resultado = ::Autonomia::Agents::Tools::AsyncPublisher.new(run: run).publish!(entrega)
    ::Autonomia::Agents::Tools::EntregaAceita.registrar(run, entrega, resultado).aceita?
  end
end
