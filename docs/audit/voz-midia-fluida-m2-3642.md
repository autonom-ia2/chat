# Voz: mídia fluida na ligação (#3706, #3642 M2)

## O que muda

- A agente de voz sabe se o que mandou por escrito durante a ligação chegou ao WhatsApp do cliente (entregue, visto,
  não saiu, ainda não apareceu em 15 s). Só o "não saiu" a faz falar na hora; o resto é contexto (desenho 4.5.1 regra
  6 e 4.5.4: ela não comenta a entrega por conta própria e nunca diz que ele abriu).
- Fotos seguidas do cliente viram um comentário só: o comentário espera 4 s sem mensagem nova (teto de 15 s).

## Decisões

- O status vem da caixa (o conector WAHA devolve entregue e lido). Conferido em produção, só leitura, 11/12/2026:
  101 de 101 mensagens do robô em 3 dias com ✓✓; entregue em ~7,6 s (p95 10,3 s). Por isso a espera de 15 s.
- O pedido citava "Chegou aí? Vi que já abriu." Ficou de fora pela regra 6 do desenho (o diretor de arte concordou):
  saber que foi visto serve para não perguntar à toa.
- O "ainda não apareceu" deixou de pedir fala por conta própria (diretor de arte, 6/10 na primeira rodada): vira
  contexto e ela fala o principal quando o cliente diz que não está vendo ou o próximo passo depende da mensagem.
- O "não saiu" leva o que o cliente precisa ter na mão ao combinado da ligação, com a equipe (o turno de depois a
  chama). Reenviar na hora não existe hoje (`mandar_por_escrito` não repete o mesmo texto).
- As mensagens da voz são reconhecidas em Ruby: o `content_attributes` é gravado em JSON duplo, e `->>` no SQL não o lê.

## Validação

- RuboCop limpo nos arquivos tocados (Ruby 3.4.13). RSpec só na CI.
- Revisões: `/code-review`, Codex (2 achados, consertados) e re-revisão do delta; diretor de arte nas falas.

## Fica para a prova

- Calibrar sossego e teto com fotos da galeria no 4G durante a ligação.
- Medir se o comentário descartado (sequência que acaba com alguém falando) faz falta.
- No GPT-Live a orientação entra na instrução da sessão: conferir que "Agora, uma vez só" basta.
