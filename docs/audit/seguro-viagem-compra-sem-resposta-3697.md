# Seguro viagem: compra sem resposta não trava a venda (#3697)

## Decisão
- A API da Universal que conhecemos só consulta e cancela carrinho pelo número (`StatusPagamento`, `Cancelamento`,
  `Voucher`, `Bilhete`). Na compra sem resposta o número não chega, então o carrinho órfão não dá para retomar
  automaticamente.
- Caminho C, aprovado pela coordenação da frente Voz e Vídeo: marcar a tentativa na cotação (sob o lock e na mesma
  transação) e tentar de novo. Se a Universal não criou o carrinho, a venda segue sozinha. Se ela recusar enquanto a
  marca vale (24 h), a equipe recebe uma nota com o que fazer, o modelo não passa a conversa nem pede dado de novo, e o
  pedido seguinte com os mesmos dados compra.
- Em aberto (B): perguntar à Universal se há consulta de carrinho por CPF ou cotação, ou uma chave idempotente no
  `POST /v1/Compras`. Com isso, a recuperação vira automática. Mapear o portal só com OK do Rodrigo.

## Validação
- `ruby -c` e RuboCop nos arquivos tocados (Ruby 3.4.13): sem ofensas.
- rspec só na CI (regra do repositório).
- Revisões: `/code-review` (high) e Codex.

## Fora deste PR
- Retomada automática sem o cliente pedir de novo (por exemplo, um aviso quando a equipe cancela).
- Compra com carrinho e sem link (`sem_link`): o número do carrinho chega e poderia ser cancelado sozinho.
