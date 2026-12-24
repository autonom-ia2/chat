# O que o Guia começou a fazer por um cliente e não se sabe se terminou (#4083): o processo caiu entre a ação e a anotação.
#
# Na dúvida, ele não faz de novo: o cliente poderia receber duas vezes. A pessoa lê que não deu para saber, com um botão por
# cliente (`TelaDoCliente`). Quem escreve isto é o servidor, e não o modelo: a frase sai sempre, mesmo quando o pedido
# termina em falha, e por isso a tela não oferece "Tentar de novo", que faria tudo outra vez.
class Autonomia::Guide::SemConfirmar
  MAX_FRASE = ::Autonomia::Guide::RespostaDoFeito::MAX_FRASE
  MAX_TELAS = ::Autonomia::Guide::Contexto::MAX_ITENS

  def self.do_pedido(pedido_id) = new(::Autonomia::Guide::Turno.find_by(pedido_id: pedido_id))

  def initialize(turno)
    @conversa_do_guia = turno&.conversa
    @passos = Array(turno&.execucao&.passos).select { |passo| passo['ok'].nil? && passo['alvo'].present? }
  end

  def any? = @passos.any?

  # A resposta do Guia, com o aviso no fim e os botões dele na frente dos outros.
  def na_resposta(resultado)
    return resultado unless any?

    do_modelo = Array(resultado.navigations).reject { |outra| telas.any? { |tela| mesma?(tela, outra) } }
    todas = [*telas, *do_modelo].first(MAX_TELAS)
    ::Autonomia::Guide::Chat::Result.new(
      **resultado.to_h, text: [resultado.text.presence, texto].compact.join("\n\n"), navigation: todas.first, navigations: todas,
                        available: true, retido: nil, do_servidor: resultado.do_servidor || resultado.text.blank?
    )
  end

  # Como o turno que falhou fica guardado: com o aviso no lugar da falha. {} quando não há dúvida.
  def no_turno = any? ? { status: ::Autonomia::Guide::Turno::PRONTO, resposta: texto, navegacoes: telas } : {}

  private

  def texto
    linhas = @passos.map { |passo| "- #{passo['frase'].to_s.squish.truncate(MAX_FRASE)}" }
    [[traduzir('nao_deu'), '', *linhas].join("\n"), traduzir(telas.any? ? 'como_ver' : 'como_ver_sem_botao')].join("\n\n")
  end

  def telas
    @telas ||= begin
      tela = ::Autonomia::Guide::TelaDoCliente.new(account: @conversa_do_guia.account, user: @conversa_do_guia.user)
      @passos.filter_map { |passo| tela.de(passo['acao'], passo['alvo']) }.uniq.first(MAX_TELAS)
    end
  end

  def mesma?(tela, outra)
    outra = outra.to_h.deep_stringify_keys
    tela['query'].blank? && tela['route_name'] == outra['route_name'] && tela['params'] == outra['params'].to_h.transform_values(&:to_s)
  end

  def traduzir(chave) = I18n.t("autonomia.guide.sem_confirmar.#{chave}")
end
