# Caixa WAHA: nome, formatação e autoria (#3330, #1732, #1941 item 3)

Etapa 3 do épico #3325. Sem migration, sem flag e sem mudar texto nem remetente gravados.

## Decisões

- **Nome.** Um lugar só decide o que é nome automático (`Waha::NomeAutomatico`): comparação exata com os códigos e o
  telefone do próprio contato. A agenda (`Waha::AgendaDoContato`) usa a mesma regra.
- **Telefone formatado no padrão internacional** (`+55 11 98765-4321`), o que a caixa oficial já grava e as telas já
  reconhecem como telefone.
- **Contato antigo que volta por uma caixa WAHA.** O servidor o acha pelo telefone, pelo identificador ou pelo e-mail e o
  reaproveita. Se o nome dele é automático, é trocado na hora pelo nome que o conector mandou ou pelo telefone formatado.
- **Quando o nome é buscado no WhatsApp.** Na mensagem do cliente e na da equipe, pelo painel ou pelo celular. Por
  contato, 1 busca por hora para as do cliente e 1 para as da equipe; por sessão, 1 consulta a cada 5 s. As da equipe contam
  à parte para não gastar a busca da resposta, quando o nome do perfil pode aparecer. Histórico importado, nota da equipe e
  envio automático ficam de fora.
- **Nome automático não é tratado como nome de pessoa** nos convites de agendamento: ninguém é chamado de "Contato".
- **Formatação só na leitura.** O conector converte o texto do app para markdown antes de gravar. A tela lê esse formato
  nas mensagens da caixa WAHA, então as antigas também ficam certas. As linhas que o próprio conector escreve são
  reconhecidas por igualdade ou início exato.
- **Autoria.** Mensagem do celular numa caixa WAHA mostra quem atendia na hora. Sem ninguém: "Você" na citação, ícone
  neutro no áudio e "Equipe" na busca.
- **Caixas oficial e híbrida não mudam**, inclusive a autoria.

## Limites conhecidos

O conector perde informação em poucos casos, e a tela não tem como recuperar: `_*os dois*_` chega só como negrito, e
`*a*_b_` colado chega sem separação. Citação antiga de outra conversa, mandada pelo celular antes desta mudança, continua
com o itálico em negrito, porque não guarda que veio do celular.

## Validação

- Tela: vitest de `components-next/conversa-canal`, `components-next/message` e `modules/search`, eslint e as checagens
  de tradução, Guia e Central.
- Servidor: rspec só na CI.
- Contatos antigos: a tarefa não rodou em produção. Passo a passo em `docs/runbooks/waha-nomes-dos-contatos.md`.
