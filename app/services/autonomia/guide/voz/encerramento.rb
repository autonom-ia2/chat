# Fecha uma conversa por voz e cobra uma vez só (#4086). Pode ser chamado quantas vezes for, por caminhos diferentes (a
# pessoa encerrou, a nova assumiu, a varredura): só quem muda o estado para `encerrada` grava o custo.
#
# O tempo é o que a OpenAI informa ao servidor. Sem ele, vale o relógio daqui. Nunca o número do navegador.
class Autonomia::Guide::Voz::Encerramento
  FEATURE = 'guia_voz'.freeze
  # A OpenAI cobra no mínimo 15 s e encerra em 2 horas.
  COBRANCA = (15..7200)
  # Depois do último batimento, o tempo que a OpenAI leva para notar a aba morta.
  SOBRA = 30.seconds

  def initialize(sessao)
    @sessao = sessao
  end

  # Levanta `FimDaSessao::Falhou` quando a OpenAI não respondeu: quem chama tenta de novo.
  def perform
    return if @sessao.encerrada?

    fechar(::Autonomia::Guide::Voz::FimDaSessao.new(@sessao).segundos)
  end

  def fechar(segundos = nil)
    segundos = (segundos || pelo_relogio).to_i.clamp(COBRANCA)
    ::Autonomia::Guide::SessaoDeVoz.transaction do
      custo = ::Crm::Ai::PricingDaVoz.cost(model: @sessao.modelo, usage: { seconds: segundos })
      gravou = ::Autonomia::Guide::SessaoDeVoz.por_encerrar.where(id: @sessao.id).update_all( # rubocop:disable Rails/SkipsModelValidations
        status: ::Autonomia::Guide::SessaoDeVoz::ENCERRADA, segundos: segundos, custo: custo, encerrada_em: Time.current, updated_at: Time.current
      )
      cobrar(segundos) if gravou == 1
    end
  end

  private

  def pelo_relogio
    [@sessao.batimento_em + SOBRA, Time.current].min - @sessao.created_at
  end

  def cobrar(segundos)
    ::Crm::Ai::UsageRecorder.record(account: @sessao.account_id, feature: FEATURE, model: @sessao.modelo,
                                    usage: { type: 'duration', seconds: segundos })
  end
end
