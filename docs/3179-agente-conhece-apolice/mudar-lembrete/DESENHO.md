# Mudar o lembrete da renovação depois de guardar (#4158)

Só desenho. O código começa depois do NO AR do #4152, sobre a main.

**Quem é:** a pessoa da corretora com o seguro de outra corretora aberto.
**O que quer:** ligar ou desligar o lembrete, porque o cliente mudou de ideia ou alguém respondeu errado.
**Caminho mais curto:** abrir o seguro, ver se está ligado e mudar com um toque, sem descer a tela.

## O que o lembrete faz
O seguro entra nas renovações da equipe. Com o #4154 (S1), na conta que liga o lembrete ao cliente, ele também decide se o cliente recebe WhatsApp 30, 15 e 7 dias antes. A linha diz a verdade de cada caso.

## Onde fica
Na gaveta do seguro, depois da frase de quando vence e, quando existe, da seção "Renovação". O "Pagamento" da S5 (#4146) vem em seguida.

## O que a linha diz (rodada 2)
| Situação | Ligado | Desligado |
|---|---|---|
| O cliente ainda vai receber mensagem | Ligado. Marina recebe um WhatsApp antes de vencer. | Desligado. Marina não recebe o WhatsApp. |
| Sem mensagem, longe do fim | Ligado. Perto de vencer, aparece nas suas renovações. | Desligado. O seguro fica só guardado na ficha. |
| Sem mensagem, já dentro do prazo da conta | Ligado. Em até 1 hora, aparece nas suas renovações. | igual |
| Sem mensagem e sem funil escolhido | Ligado. Falta escolher onde as renovações aparecem. + "Escolher onde aparecem" | igual |
| O mesmo, para quem não pode ajustar | Ligado. Peça a um administrador para escolher onde as renovações aparecem. | igual |

Sem o nome, "o cliente". "Escolher onde aparecem" abre "Ajustar renovações", na escolha do funil; ao voltar, a pessoa cai neste mesmo seguro.

## Como funciona
- A linha inteira é o toque (`role="switch"`). Sem pergunta e sem "Desfazer": tocar de novo desfaz.
- Muda na hora. Se o servidor não guardar, volta ao que era, e o erro entra na própria linha: "Não consegui desligar. Toque de novo." ou "Não consegui ligar. Toque de novo." Ele some no toque seguinte. O leitor de tela o ouve por uma região `sr-only` com `role="alert"`, fora do interruptor.
- Dois toques seguidos: vale o último.
- Quem só pode ver lê a linha, sem o interruptor e sem o link.
- Interruptor na medida do projeto (28 x 48), com o trilho desligado mais escuro.

## Quando não aparece
- Seguro da carteira da corretora, seguro vencido ou renovação encerrada.
- Renovação aberta, quando não há mensagem ao cliente por vir: ali quem manda é a "Renovação".
- Card apagado do CRM: o lembrete não teria efeito.

## Prints
`rodada-2/`: protótipo dentro da gaveta de verdade, com dados de exemplo. `rodada-1/` foi reprovada com 6. **Rodada 2 aprovada pelo diretor de arte com 9 em todas as telas** (24/12); `5c` e `8b` foram feitos depois, a pedido dele.

## Para o código, depois
- Começa depois do NO AR do #4152 e do PR da gaveta da S5 na main. A parte do WhatsApp depende do #4154; sem ele, valem as outras frases.
- O servidor manda a situação pronta; a tela não adivinha. O "vai receber" é calculado como se o lembrete fosse ligado agora: existe um momento de 30, 15 ou 7 dias, de hoje em diante, que ainda não saiu, e o cliente pode receber. Vale igual para ligado e desligado. `Destinatarios` não serve direto: só olha até 36 dias e exclui quem está sem lembrete. Conta sem WhatsApp pronto para mandar usa as frases sem mensagem. Depois do toque, a linha não some enquanto a gaveta estiver aberta.
- Muda só `lembrete_aceito_em`, com o seguro travado. Desligar com o card aberto para as mensagens e não mexe no card. Se o card nasceu no meio, sem mensagem ao cliente, a gaveta relê e diz "A renovação já começou."
- A resposta nova entra na história. Sem migration.
- A mesma verdade precisa valer na pergunta de quando se guarda o seguro (#4126): "Perto de vencer, ele aparece nas suas renovações."

## Combinado com a S5 (24/12)
- O código parte da main com o #4149 (S7) e o #4155 (S5) dentro.
- Ao guardar, juntar só o campo do lembrete ao seguro da tela (`{ ...seguro.value, ... }`): trocar o seguro inteiro por uma resposta sem `pagamento`, `corretorNaApolice` e `lendoPagamento` apaga o "Pagamento".

## Aceito pela coordenadora (24/12)
- A linha fica visível enquanto o cliente ainda puder receber mensagem.
- A pergunta de quando se guarda o seguro também diz que o cliente recebe WhatsApp, nesta mesma entrega, só depois que o #4154 entrar.
- Os prints `5c` e `8b` vão ao diretor de arte junto com a tela pronta.
- O código começa no aviso da coordenadora, com #4152, #4149 e #4155 na main.
