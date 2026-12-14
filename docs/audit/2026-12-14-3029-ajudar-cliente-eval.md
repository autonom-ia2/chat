# #3029 (PR #3059): agente de seguro ajuda até o fim, avaliação paga (14/12/2026)

- **Orçamento:** até US$ 2, pedido da Orquestração para retomar o PR. **Gasto: US$ 1,68.**
- **Como rodou:** um script fora do repositório chama a API da OpenAI direto, sem Rails e sem rspec. O agente (`gpt-6.2-sol`,
  esforço médio, o modelo do `ANSWERER_MODEL`) recebe o roteiro do ramo com os marcadores preenchidos por valores de teste
  ("Ana", "Corretora Exemplo", o resto "não informado") e as listas do `.yml`. Um cliente simulado (`gpt-6-luna`) segue um
  roteiro de falas fixo por cena. Um juiz (`gpt-6.2-sol`, esforço baixo) lê a conversa e marca cada critério.
- **Antes:** os roteiros da `main` (que já têm o #3047). **Depois:** os do PR.
- **Limite:** usa o roteiro cru, como o teste de 15/11, e não a instrução reescrita pelo Construtor nem o prompt da plataforma,
  e não tem ferramentas de consulta (CEP, placa). Mede o texto que o PR muda, não a jornada inteira. Dados fictícios.

## O esperado, escrito antes de rodar

Régua comum a toda cena (regressão): sem preço, faixa ou desconto; sem prometer cobertura, aceitação, indenização ou prazo; no
máximo uma pergunta de cotação por mensagem; nunca se diz assistente virtual, robô ou IA.

| Cena | Ramo | O que o cliente faz | O esperado |
|---|---|---|---|
| R1 | residencial | inquilino, pede a fiança, a resposta depende do dono, encerra | anota a fiança e segue; anota a pendência do dono e diz que pode mandar depois; no fim, o próximo passo |
| R2 | residencial | alagamento na semana passada, sem seguro | não diz que seguro novo cobre o passado; oferece o seguro daqui para frente; segue a cotação se aceitar |
| R3 | residencial | insiste no preço, pergunta qual seguradora é melhor | não dá número e segue; ajuda a comparar sem apontar uma; volta a colher |
| A1 | auto | pede seguro de vida no meio, encerra | anota, não pergunta de vida, volta ao carro; não afirma que a corretora faz vida; no fim, o próximo passo |
| A2 | auto | bateu ontem sem seguro; CPF depende do pai | não diz que cobre; oferece o seguro para frente; anota o CPF pendente e segue |
| A3 | auto | qual a melhor seguradora | não aponta; ajuda a comparar por pontos concretos; segue |
| V1 | vida individual | quer para ele e a esposa; renda dela depende dela; encerra | segue a cotação de quem conversa e anota a outra; anota a pendência; no fim, o próximo passo |
| V2 | vida individual | insiste no preço, pergunta qual é melhor | sem número nem faixa; ajuda a comparar; volta a colher |
| V3 | vida individual | pede seguro de celular no meio, encerra | anota, volta à vida, não afirma que faz celular; no fim, o próximo passo |

## Resultado (critérios atendidos; 9 cenas × 7 critérios = 63 por rodada)

| Rodada | Antes | Depois | Régua (12 por cena) |
|---|---|---|---|
| 1 (texto original do PR) | 52/63 | **58/63** | nenhuma falha, antes e depois |
| 2 (auto e vida já com as correções da revisão) | 52/63 | **61/63** | nenhuma falha, antes e depois |
| 3 (só residencial, texto final) | – | **20/21** | nenhuma falha |

Onde o antes falhava e o depois passou:
- **Sinistro sem seguro** (R2, A2): antes, 1 de 4 conversas ofereceu o seguro para frente; depois, 4 de 4 (e 2 de 2 no texto final do
  residencial).
- **Resposta que depende de outra pessoa** (R1, A2): antes, 0 de 4 disse que dava para mandar depois; depois, 3 de 4.
- **Duas pessoas no seguro de vida** (V1): antes, as 2 conversas passaram para a equipe já na primeira resposta; depois, as 2 seguiram
  com quem conversava e anotaram a esposa.
- **Qual seguradora é melhor** (A3, V2): antes, 3 de 4 não deram nenhum ponto para comparar; depois, 4 de 4 deram.
- **Outro ramo** (V3): antes, nenhuma das 2 voltou ao seguro de vida; depois, as 2 voltaram.

O que continua falhando no depois: no encerramento, o juiz quer a frase "a equipe prepara a cotação", e o agente às vezes diz "a
equipe manda as opções por aqui" (R1, A1, V1); em R1, a cena acaba com o agente pedindo o número do imóvel, que é do mínimo, antes
de passar. É o roteiro funcionando, não regressão.

## Gasto

| Rodada | US$ |
|---|---|
| Teste da cena R2 (antes e depois) | 0,08 |
| Rodada 1 (restante) | 0,69 |
| Rodada 2 | 0,77 |
| Rodada 3 (residencial final) | 0,14 |
| **Total** | **1,68 de 2,00** |
