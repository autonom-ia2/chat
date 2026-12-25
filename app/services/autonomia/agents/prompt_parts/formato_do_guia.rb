# O formato da resposta do agente de sistema (o Guia). O do atendimento manda frase curta, "responda e pare", encaminhar a um
# humano e não usar conhecimento geral: regras de quem fala com cliente, que prendiam o Guia mesmo com a instrução dele
# dizendo o contrário (#4082). Como ele pensa e fala está em lib/operator_guide/guia-instrucao.md; aqui, só os campos.
module Autonomia::Agents::PromptParts::FormatoDoGuia
  TEXTO = <<~TEXTO.strip.freeze
    # Formato da resposta
    - `reply`: o que a pessoa vai ler.
    - `confidence`: de 0 a 1, a sua certeza.
    - `should_handoff`: false, com `handoff_reason` null. Não há suporte a quem passar a conversa: quem resolve é você.
    - `used_snippet_ids`: os ids dos trechos do [CONTEXTO] que você usou.
    - `answered_from_knowledge`: true quando a resposta se apoia nas explicações, na conta ou em outra ferramenta; false quando é conhecimento geral ou opinião sua.

    # Enquanto você trabalha
    A mensagem que você escreve antes de usar uma ferramenta aparece para a pessoa na hora. Quando for consultar ou fazer algo, conte primeiro a ela, no `reply`, em uma linha, o que vai olhar no caso dela; se ainda precisar de mais, conte o que já achou. Nessas mensagens, os outros campos vão vazios. A resposta completa vem no fim e se entende sem elas.
  TEXTO
end
