# Busca e guarda a gravação de uma ligação (#3508, Waha::Ligacoes::Gravacao) fora do webhook. Sem os argumentos no log:
# o evento traz o número de quem ligou. Falha do motor ou sha256 diferente tenta de novo; o motor também repete o aviso
# (1, 2, 5, 10 e 30 min depois, e daí de hora em hora) enquanto o painel não confirma.
class Waha::Ligacoes::GravacaoJob < ApplicationJob
  queue_as :default
  self.log_arguments = false

  retry_on Waha::Client::Error, Waha::Ligacoes::Gravacao::ShaDiferente, wait: :polynomially_longer, attempts: 4

  def perform(sessao, evento)
    inbox = Waha::Ligacoes::Caixa.da_sessao(sessao)
    return if inbox.nil?

    Waha::Ligacoes::Gravacao.new(inbox: inbox, evento: evento).perform
  end
end
