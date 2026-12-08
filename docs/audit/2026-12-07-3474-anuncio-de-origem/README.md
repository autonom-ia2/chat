# #3474 — filtro "O último anúncio que o cliente clicou", "contém" em texto e aviso de valor sem correspondência

Base: branch do #3471 / PR #3473 (aviso numérico), porque o aviso novo usa o mesmo lugar da tela.

## Decisões

- `card.anuncio` devolve o nome do **último anúncio que o cliente clicou** (decisão do Rodrigo, 08/12/2026: "O
  último clicado"): o mais recente entre o formulário de anúncio (`captured_at`) e os cliques de anúncio das conversas do
  card (`touched_at`). O formulário não vence só por existir; sem data conta como o mais antigo (como o toque legado) e,
  empatando, vale o formulário (`Valores::Anuncio`). O filtro se chama "O último anúncio que o cliente clicou" na tela, no
  catálogo e nos textos. Continua valor protegido por `Crm::AnuncioDeOrigem` (`meta_ads_view`).
- O nome do clique é o mesmo que a tela Campanhas › Anúncios mostra (#3495, PR #3496, como
  `Crm::MetaAds::Panel::Report#ad_look`): o do cadastro de anúncios da conta (`Crm::MetaAdObject`, pelo id do anúncio do
  toque), senão o `ad_name` gravado no toque, senão o título do clique (`headline`). A lista do editor (`NomesDeAnuncio`)
  segue a mesma ordem, então o nome escolhido na lista é o que o filtro lê.
- Valor protegido que quem ligou não pode ler falha fechado: a condição dá "não" em qualquer operador e o histórico do
  "se" diz o porquê, só quando a leitura bloqueada decidiu o "não". Para `card.valor` (valor de venda) isso muda o
  significado de "vazio", "diferente" e "não contém" para quem ligou sem `sales_value_view`. O editor avisa quando a
  automação ligada usa um valor que quem ligou não lê (`SemAcessoAoValor`), porque o "Só se" do gatilho não gera execução
  e não deixa histórico.
- O catálogo oferece os nomes reais da conta (`NomesDeAnuncio`, no mesmo GET `automacoes/passos`, para não criar rota
  GET nova). "É" e "não é" escolhem da lista; "contém" e "não contém" escrevem o pedaço, e o aviso diz quando nenhum
  anúncio da conta o tem. Lista guardada por 15 minutos por conta, das conversas com atividade e cards dos últimos 180 dias, renovada a cada abertura do editor.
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

## Nome do anúncio sem a conexão de Anúncios da Meta (resolvido no #3495)

O `ad_name` do toque só é gravado pelo `EnrichTouchesJob` (fila `low`), e só quando a conta tem Anúncios da Meta
conectados. Na conta sem conexão (Anúncios sem login, #1960), nenhum toque tinha `ad_name`, o cadastro de anúncios só
tinha as linhas da foto do clique (sem nome) e o filtro lia vazio: nunca casava. O PR #3496 passou a ler o nome na ordem
da tela (cadastro → `ad_name` → `headline`), e o título do clique chega junto com a mensagem, sem esperar job.

Consequência: se a conta conectar os Anúncios da Meta depois, o nome interno da Meta passa a valer no lugar do título,
na tela, na lista e no filtro. Uma condição montada sobre o título ("é igual a" ou "contém") pode deixar de casar: depois
de conectar, revisar as automações que filtram por anúncio. Para filtrar por anúncio, prefira "é igual a" com os
anúncios escolhidos da lista, num grupo "pelo menos uma": "contém" com uma palavra deixa de fora o anúncio cujo nome não
tem a palavra.
