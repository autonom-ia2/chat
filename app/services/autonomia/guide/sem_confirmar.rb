# O que o Guia começou a fazer por um cliente e não se sabe se terminou (#4083): o processo caiu entre a ação e a anotação.
#
# Na dúvida, ele não faz de novo: o cliente poderia receber duas vezes. A pessoa lê que não deu para confirmar, com o botão
# da tela em que ela vê. Quem escreve isto é o servidor, e não o modelo: a frase sai sempre, mesmo quando o pedido termina
# em falha, e por isso a tela não oferece "Tentar de novo", que faria tudo outra vez.
class Autonomia::Guide::SemConfirmar
  MAX_FRASE = ::Autonomia::Guide::RespostaDoFeito::MAX_FRASE

  def self.do_pedido(pedido_id) = new(::Autonomia::Guide::Turno.find_by(pedido_id: pedido_id))

  def initialize(turno)
    @passos = Array(turno&.execucao&.passos).select { |passo| passo['ok'].nil? && passo['alvo'].present? }
  end

  def any? = @passos.any?

  # A resposta do Guia, com o aviso no fim e o botão na frente dos outros.
  def na_resposta(resultado)
    return resultado unless any?

    telas = [tela, *Array(resultado.navigations)].compact.first(::Autonomia::Guide::Contexto::MAX_ITENS)
    ::Autonomia::Guide::Chat::Result.new(
      **resultado.to_h, text: [resultado.text.presence, texto].compact.join("\n\n"), navigation: telas.first, navigations: telas,
                        available: true, retido: nil, do_servidor: resultado.do_servidor || resultado.text.blank?
    )
  end

  # Como o turno que falhou fica guardado: com o aviso no lugar da falha. {} quando não há dúvida.
  def no_turno = any? ? { status: ::Autonomia::Guide::Turno::PRONTO, resposta: texto, navegacoes: [tela].compact } : {}

  private

  def texto
    linhas = @passos.map { |passo| "- #{passo['frase'].to_s.squish.truncate(MAX_FRASE)}" }
    [[traduzir('nao_deu'), '', *linhas].join("\n"), traduzir('como_ver')].join("\n\n")
  end

  # No formato dos botões de tela do Guia. A conversa e o contato, quando a ação diz qual; senão, a tela do assunto.
  def tela
    acao = @passos.first['acao']
    alvo = @passos.first['alvo']
    da_rota = ->(assunto) { alvo['id'] if acao.start_with?("POST #{assunto}/:id") }
    conversa = alvo['conversation_id'] || da_rota.call('conversations')
    return destino('inbox_conversation', 'conversation_id' => conversa.first) if conversa

    contato = alvo['contact_id'] || da_rota.call('contacts')
    return destino('contacts_edit', 'contactId' => contato.first) if contato

    rota, parametros = ::Autonomia::Guide::TelaDoAssunto.de(acao)
    destino(rota, parametros.to_h.stringify_keys) if rota
  end

  def destino(rota, parametros) = { 'route_name' => rota, 'params' => parametros, 'highlight' => nil }

  def traduzir(chave) = I18n.t("autonomia.guide.sem_confirmar.#{chave}")
end
