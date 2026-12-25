# A pessoa corrigiu o CNPJ ou o site em "O que o Guia anotou" (#4087). O que veio do antigo já saiu; aqui o Guia lê a
# empresa certa e preenche de novo, sem perguntar nada. Não achou: fica como a pessoa deixou.
class Onboarding::RelerEmpresaJob < ApplicationJob
  class NaoAchou < StandardError; end

  # A consulta pública cai às vezes. Tenta de novo sem ninguém pedir; no fim, fica como a pessoa deixou.
  ESPERAS = [1.minute, 10.minutes, 1.hour].freeze

  queue_as :medium
  self.log_arguments = false
  discard_on ActiveJob::DeserializationError
  retry_on(NaoAchou, wait: ->(vezes) { ESPERAS[vezes - 1] }, attempts: ESPERAS.size + 1) { nil }

  # `fato`: a anotação corrigida (`Autonomia::Guide::Memoria`), lida agora. `corrigido`: o que a pessoa escreveu. Ela já
  # trocou de novo: a leitura é da outra correção, e uma tentativa atrasada não traz de volta o que ela apagou depois.
  def perform(fato, corrigido = fato.texto)
    return unless fato.mesmo?(corrigido)

    # Sem o nome da conta nem o e-mail do cadastro: eles levariam de volta à empresa antiga.
    resultado = Onboarding::Empresa::Descoberta.new(nome: nil, email: nil, resposta: { fato.chave.to_sym => fato.texto }).perform
    raise NaoAchou if resultado.situacao == :nada
    return unless resultado.situacao == :clara

    # O endereço como a pessoa escreveu ("www.loja.com.br/contato"): é por ele que se confere se ela não trocou de novo.
    achada = resultado.achadas.first.to_h.stringify_keys.merge(fato.chave => fato.texto)
    # Com a conta travada, como no "não é a minha empresa": um espera o outro, e nada da empresa recusada fica para trás.
    fato.account.with_lock { Onboarding::Empresa::NaMemoria.new(account: fato.account, autor: fato.autor).completar(achada) }
  end
end
