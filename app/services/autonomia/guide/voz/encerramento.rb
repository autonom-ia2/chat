# Fecha uma conversa por voz e cobra uma vez só (#4086). Pode ser chamado quantas vezes for, por caminhos diferentes (a
# pessoa encerrou, a nova assumiu, a varredura): só quem muda o estado para `encerrada` grava o custo. A que ainda está
# aberta não se mexe: antes ela precisa sair do ar (`SessaoDeVoz.tirar_do_ar`).
#
# O tempo é o que a OpenAI informa ao servidor. Sem ele, vale o relógio daqui. Nunca o número do navegador.
class Autonomia::Guide::Voz::Encerramento
  class NaoCobrou < StandardError; end

  FEATURE = 'guia_voz'.freeze
  # Mais que o prazo do `FimDaSessao`.
  TRAVA = 30.seconds
  # A OpenAI cobra no mínimo 15 s e encerra em 2 horas.
  COBRANCA = (15..7200)
  # Depois do último batimento, o tempo que a OpenAI leva para notar a aba morta.
  SOBRA = 30.seconds

  def initialize(sessao)
    @sessao = sessao
  end

  # Levanta `FimDaSessao::Falhou` quando a OpenAI não respondeu: quem chama tenta de novo.
  def perform = um_por_vez { encerrar }

  # A OpenAI não respondeu nenhuma vez: fecha com o que o servidor sabe.
  def desistir = um_por_vez { fechar }

  # O tempo real, se já foi lido; senão, o relógio. Chamado direto só por quem não pode esperar a trava: a exclusão da
  # pessoa, que apaga a sessão em seguida.
  def fechar
    segundos = (@sessao.segundos.positive? ? @sessao.segundos : pelo_relogio).to_i.clamp(COBRANCA)
    ::Autonomia::Guide::SessaoDeVoz.transaction do
      custo = ::Crm::Ai::PricingDaVoz.cost(model: @sessao.modelo, usage: { seconds: segundos })
      gravou = ::Autonomia::Guide::SessaoDeVoz.encerrando.where(id: @sessao.id).update_all( # rubocop:disable Rails/SkipsModelValidations
        status: ::Autonomia::Guide::SessaoDeVoz::ENCERRADA, segundos: segundos, custo: custo, encerrada_em: Time.current, updated_at: Time.current
      )
      cobrar(segundos) if gravou == 1
    end
  end

  private

  # O segundo processo ouviria "não existe mais" e gravaria a estimativa no lugar do tempo real que o primeiro acabou de
  # receber. Ele sai sem fazer nada: se o primeiro cair no meio, a varredura volta a esta sessão.
  def um_por_vez
    Redis::LockManager.new.with_lock("autonomia:guide:voz:#{@sessao.id}", TRAVA) do
      yield if @sessao.reload.encerrando?
    end
  end

  # O tempo real é gravado antes da cobrança: se ela falhar, a próxima tentativa não o perde. Já com o mínimo: menos de um
  # segundo viraria zero, que quer dizer "ainda não lido".
  def encerrar
    lidos = ::Autonomia::Guide::Voz::FimDaSessao.new(@sessao).segundos if @sessao.segundos.zero?
    @sessao.update!(segundos: lidos.ceil.clamp(COBRANCA)) if lidos
    fechar
  end

  def pelo_relogio
    [@sessao.batimento_em + SOBRA, Time.current].min - @sessao.created_at
  end

  # O UsageRecorder engole o erro e devolve nil. Aqui, sem o registro a sessão não fecha: a varredura volta a ela.
  def cobrar(segundos)
    ::Crm::Ai::UsageRecorder.record(account: @sessao.account_id, feature: FEATURE, model: @sessao.modelo,
                                    usage: { type: 'duration', seconds: segundos },
                                    chave: @sessao.origem_da_chave) || raise(NaoCobrou)
  end
end
