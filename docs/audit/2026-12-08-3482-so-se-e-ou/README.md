# #3482 — "e" e "ou" no "Só se", com grupos

Base: branch do #3474 / PR #3477 (que está sobre o #3473). Os três sobem juntos no mesmo deploy, cada um com seu review.

## Decisões

- A receita e o motor não mudam: `gatilho.filtros` continua uma lista (o "e") em que cada item é uma condição ou um
  grupo `{ todas }` / `{ alguma }`. Automações já salvas abrem e rodam iguais; sem migração.
- A tela lê a lista em duas camadas (`livre/condicoes.js`): o topo ("todas são verdade" / "pelo menos uma é verdade") e
  um nível de grupo com a mesma escolha. "Pelo menos uma" no topo é guardado como um único grupo `{ alguma }`, que vale
  o mesmo que ele sozinho. Sem caixinha de "e"/"ou" entre linhas, sem parênteses.
- Grupo vazio nunca existe: `todas` vazio passaria tudo e `alguma` vazio nunca passaria. "Pôr um grupo" pede a primeira
  condição no painel (cancelar não cria nada); tirar a última linha leva o grupo junto, e o painel avisa antes.
- Grupo fundo demais (o que o Guia monta com três níveis) continua como frase, e a pessoa pode tirá-lo inteiro.
- Ensaio: `Condicao#detalhe` devolve a mesma forma da condição com `passou` em cada nó; o ensaio manda `filtros` só no
  "fora do filtro", e a tela casa isso com os filtros que valiam no momento do ensaio (copiados com cada conversa). Se a forma não bate, fica a frase de sempre.
- Tirar um grupo inteiro pergunta antes, na própria tela; grupo de uma linha só avisa como seguir. O bloco de texto novo é `E_OU` (o `GRUPOS` já era dos grupos de passos).

## Validação

- Front: vitest das pastas `automacoes` e `i18n` (86 arquivos, 942 testes), eslint sem erro e prettier limpo.
- Back: sem Ruby 3 nem rspec nesta máquina; specs de `Condicao#detalhe` e do ensaio escritos, validação só pela CI.

## Fora de escopo

- Mais de um nível de grupo dentro de grupo.
- As condições do "se" e do "esperar até" dentro dos passos: a composta que o Guia monta ali continua como frase (a
  tela de grupos vale só para o "Só se" do gatilho).
