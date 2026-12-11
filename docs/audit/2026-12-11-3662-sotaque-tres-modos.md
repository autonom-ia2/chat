# Três modos de sotaque da agente de voz no GPT-Live (#3662; Part of #3475)

A agente de voz que atende pelo GPT-Live (flag `agente_voz_live`, #3659) passa a ter três modos de sotaque, escolhidos
na gaveta "Ligações" do agente: o padrão (paulistano da capital), um sotaque que a conta escolhe (Beta) e o sotaque da
região de quem está na ligação, pelo DDD do contato (Beta). Decisão do Rodrigo em 11/12/2026, depois de ouvir a rodada
10 do teste de sotaque ("ficou bom! segue"). Depende do PR do GPT-Live (#3660).

## Decisões

1. **Onde mora.** `config.calls.sotaque = { modo, escolhido }`, dentro da regra de ligações do agente
   (`Autonomia::Agents::LigacoesDoAgente`), que a gaveta já grava num PATCH só. Sem migration. Sai o `config.accent`
   do #3659 (nunca teve tela nem uso fora da prova).
2. **Os modos.** `padrao`; `escolher`, com `escolhido` obrigatório entre os 9 sotaques de `Voz::Sotaque::ESCOLHIVEIS`
   (o paulistano não entra: já é o padrão); `ddd`, pelo mapa `Voz::SotaquePorDdd` (o decidido pelo Rodrigo). No `ddd`
   e no `padrao` o `escolhido` pode ficar guardado, para quando a pessoa voltar ao `escolher`.
3. **A cena.** No `escolher` e no `ddd`, a variante c da rodada 10: a agente atende por telefone os clientes da região;
   só no `ddd` a instrução afirma que quem liga é de lá. A cidade da empresa nunca entra na identidade da
   agente, e a agente nunca diz onde nasceu ou mora. Blocos de cada sotaque: os da rodada 7, sem mudança.
4. **Frase a mais, conferida de ouvido** (`SO_O_JEITO`): "isso orienta só o seu jeito de falar: não comente de onde o
   cliente é, não cite a cidade e não diga que a empresa fica lá". Motivo: o DDD 27 (Vitória) cai em "clientes de Belo
   Horizonte e região". Risco: enfraquecer o sotaque. Conferida na prova paga abaixo.
5. **Caem no padrão:** DDD 11, 12, 13; DDD sem sotaque no mapa (DF, MT, MS, TO, Norte); contato sem telefone visível
   (`@lid`); número de fora do Brasil; ligação sem conversa; regra gravada torta. O DDD é lido do E.164 sem regex
   (`start_with?('+55')` e os dois dígitos seguintes).
6. **Voz masculina:** sempre o padrão, em qualquer modo (o pedido de sotaque não pega na `tempo`, teste de 10/12).
7. **Uma decisão por ligação.** `Waha::Ligacoes::Ia::Ligacao` decide o sotaque ao ser criada e usa a mesma seção na
   instrução da conversa e no clipe da saudação. No `ddd` cada região tem o seu clipe (a chave do clipe é o resumo do
   pedido, que leva a seção), gravado na primeira ligação de lá.
8. **Tela só com a flag.** `LigacoesNaTela` manda a lista `sotaques` só quando a conta tem `agente_voz_live`; sem ela
   a gaveta não mostra a escolha, e o modo gravado não faz nada (a Realtime não lê o sotaque).

## Validação do servidor

- Rubocop (Ruby 3.4.4, no M4) nos 13 arquivos Ruby alterados: sem ofensa. Consertadas 3 que já existiam em
  `spec/services/autonomia/agents/ligacoes_na_tela_spec.rb` (o CI passa o rubocop no arquivo inteiro de quem o toca).
- Roteiro em Ruby puro (sem Rails, sem banco) com `Voz::Sotaque` e `Voz::SotaquePorDdd` reais: 108 conferências, todas
  passam (os 67 DDDs do Brasil, o mapa só com DDD que existe e sem repetição, os três modos, a voz masculina, os casos
  que caem no padrão, regra torta).
- Specs escritos e relidos; o rspec só roda na CI.

## Prova paga com a instrução real (11/12/2026, 3 sessões, 209 s; US$ 0,17 de um teto de US$ 1,00)

Roteiro fora do repositório (o da rodada 10), com a seção de sotaque gerada pelo próprio `Voz::Sotaque.para` no fim
da instrução, como o `Instrucao.do_live` monta. Loja e cliente fictícios; "São Paulo" entra só como dado da loja. Sem o
DELEGAR (a prova não tem ferramentas). Voz `bossa`.

| Conversa | Modo | Cliente | Marcas na fala | Cidade citada / empresa posta lá |
|---|---|---|---|---|
| 1 | `ddd`, DDD 31 | mineiro | "cê", "viu?", "né", "direitinho" | não |
| 2 | `ddd`, DDD 51 | gaúcho | "tu podes", "capaz" | não |
| 3 | `escolher`, mineiro | sem sotaque | "cê", "viu?", "né", "direitinho" | não |

O juiz do sotaque é o ouvido do Rodrigo: os três áudios foram para a coordenação. Se a frase `SO_O_JEITO` enfraquecer
o sotaque, ela sai.
