# #3474 — filtro de anúncio de origem, "contém" em texto e aviso de valor sem correspondência

Base: branch do #3471 / PR #3473 (aviso numérico), porque o aviso novo usa o mesmo lugar da tela.

## Decisões

- `card.anuncio` devolve o `ad_name` do formulário do anúncio e, sem formulário (clique para o WhatsApp), o do último
  toque de anúncio do card (`Valores::Anuncio`). Passa a ser valor protegido por `Crm::AnuncioDeOrigem` (`meta_ads_view`).
- O catálogo oferece os nomes reais da conta (`NomesDeAnuncio`, no mesmo GET `automacoes/passos`, para não criar rota
  GET nova). "É" e "não é" escolhem da lista; "contém" e "não contém" escrevem o pedaço, e o aviso diz quando nenhum
  anúncio da conta o tem. Lista guardada por 5 minutos por conta.
- `Condicao::OPERACOES['contem']` comparava o texto inteiro. Agora, em texto, acha o pedaço sem diferenciar maiúscula
  e acento. Em lista (etiquetas) continua comparando o item inteiro.
- Aviso ao salvar (`ValorSemCorrespondencia`): não recusa, só informa (o anúncio pode aparecer depois).

## Validação

- Front: vitest da pasta `livre/specs` (63 arquivos, 657 testes) e eslint/prettier dos arquivos tocados.
- Back: sem Ruby 3 nem rspec no M2; specs escritos, validação só pela CI.
- `lib/operator_guide/automacao-passos.json` recebeu `permissao` à mão; a CI confere contra o gerador.

## Riscos

- "Contém" em automações já salvas passa a casar pedaço (`nome contém Ana` casa "Mariana"). Antes do deploy, listar
  as automações ligadas com `contem`/`nao_contem` em campo de texto (leitura de produção via Orquestração).
- `card.anuncio` agora exige `meta_ads_view`: automação cujo dono não tem a chave é recusada ao salvar, com caminho
  (pedir a permissão ou tirar o filtro).

## Revisão de jornada (diretor-de-arte) — o que entrou e o que ficou

Entrou: salvar recusa filtro de anúncio sem anúncio escolhido (o vazio casaria com quem não veio de anúncio); "vazio" e
"preenchido" falam "não veio de anúncio" e "é qualquer anúncio"; valor salvo que a conta não tem aparece com a marca
"nenhum cliente chegou por este anúncio"; mensagem de permissão sem código e com o caminho; textos do aviso dizem
"condição" (o nome que a tela usa) e a lista de anúncios quebra linha em 390 px.

Ficou para depois (Issue de seguimento): botão por linha no aviso ("Escolher o anúncio"), confirmação ao ligar com
condição que não pega ninguém, motivo separado na lista vazia (sem Anúncios da Meta × sem clientes ainda), busca por
pedaço na lista longa, juntar nomes que só mudam de maiúscula, prévia "hoje isso pega: …" no "contém", e etiqueta
escolhida da lista (hoje é texto).

## A confirmar antes de liberar

O nome do anúncio (`ad_name`) chega pelo `EnrichTouchesJob` (fila `low`, só com Anúncios da Meta conectados). Na primeira
mensagem do cliente ele pode ainda não ter chegado, e "contém auto" não casaria. Ensaiar com uma conversa nova vinda de
anúncio; se faltar, ler o anúncio do toque da própria conversa no gatilho de conversa.
