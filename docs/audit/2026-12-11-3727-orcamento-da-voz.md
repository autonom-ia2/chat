# #3727 — a instrução da voz por orçamento (Voz::Orcamento no lugar do CabeNoLive)

PR 1 da arquitetura da instrução de voz, aprovada pelo Rodrigo em 11/12/2026 ("aprovo tudo!! Precisamos fechar isso.").

## Decisões

- **Ordem do orçamento:** fixo da voz (nunca sai) > instrução (curada ou crua) > memória do cliente (até 2.000 tokens à
  frente das mensagens) > mensagens escritas (o que sobrar). A base de conhecimento continua fora (consultar_base).
- **Peça inteira:** mensagem inteira, da mais antiga; peça de memória inteira, na ordem em que a memória já ia à voz:
  o que o cliente contou antes desta conversa (inclui a última ligação de outra conversa, #3713), os dados do pedido, o
  estado da conversa e as ligações e notas desta conversa. A ordem do texto não mudou (Realtime e backend iguais).
  Revisão: a "última ligação de outra conversa" sai junto com o "antes"; se a medida mostrar que ela faz falta, ela
  vira peça própria.
- **A instrução só encolhe em último caso**, do fim do maior bloco, em fronteira de parágrafo; num parágrafo longo
  (tabela, lista), em fronteira de linha. Nunca no meio de uma linha. Uma instrução de uma linha só, sem quebra,
  sai inteira (a voz delega tudo ao backend, que a tem inteira).
- **Teto:** 16.384 − 64 (margem, #3714) − 1.000 (reserva do desenho). A reserva não foi medida: se os acréscimos da
  ligação não contam no teto das instruções, ela pode cair para 0.
- **Registro:** `instrucao_da_voz` no meta de toda call do Live (não só das cortadas): origem (curada ou crua), se
  coube no orçamento (`cabe`) e no teto do Live (`cabe_no_live`), tokens por seção (instrução, memória, mensagens, fixo, reserva, total) e quanto saiu de cada seção, em
  tokens. Sem texto. Substitui a marca `instrucao_do_live_cortada` do #3720.
- `Voz::Instrucao.cabe?` (#3723) passa a contar em tokens. Com #3720 e #3723 juntos, ela lia `CabeNoLive::TETO`, que o
  #3720 removeu: este PR conserta a junção.

- **Acréscimos durante a ligação (pedido da coordenação, 11/12):** `SessaoLive` passa a contar em tokens (o200k) o que
  acrescenta à sessão do Live: cada parte do que o cliente manda no WhatsApp tem até 400 tokens, mais o cabeçalho (36),
  e todo acréscimo fica em até 480 dos 500 do Live, cortado no último token que cabe. Antes eram 1.050 bytes por parte
  (3 bytes por token): uma tabela colada dava 624 tokens em 1.050 bytes e o Live recusava. Isso resolve a pendência
  registrada em `2026-12-11-3714-contar-tokens-da-voz.md`. O corte do acréscimo é por caractere (cortar por token partia
  emoji e o tokenizador recusava). O resultado tardio da ferramenta (até 1.000 bytes) pode agora vir em partes: elas
  levam o cabeçalho "aviso do sistema", não o "do que o cliente mandou". `ponte.rb`, `mensagens_na_ligacao.rb` e
  `espera_da_ferramenta.rb` (no #3710) não mudam.

## Reconciliação com o #3720

O #3720 (#3714) entrou na main antes deste PR e passou o `CabeNoLive` para tokens. A reconciliação ficou assim:

- **Contagem:** uma só, a do `Agents::OrcamentoDeContexto` do #3720, usada sem mudança. O `CabeNoLive` sai, e o
  `Voz::Orcamento` passa a ter o `cabe?(texto, folga:)` contra o próprio TETO.
- **`Voz::Instrucao.cabe?`:** fica a regra do #3720 com o #3723. A instrução mantida fica fechada sem medir, a não ser
  pela instrução de voz. A FOLGA é uma só, de 2.500 tokens.
- **Medição em produção:** a chave `instrucao_do_live` (tokens e conferência) continua igual. A
  `instrucao_do_live_cortada` deixa de ser gravada, e quem diz o corte agora é o `instrucao_da_voz`, com tokens e cortes
  por seção. O SELECT equivalente vai no pacote do PR, para a Orquestração trocar o roteiro no mesmo NO AR.
- **Teto:** o corte começa em 15.320 tokens (o limite menos a margem e a reserva), e não mais em 16.320. Mais ligações
  aparecem como cortadas, o que é esperado.

## Validação

- `spec/services/autonomia/agents/voz/orcamento_spec.rb`: 12/12 com o tokenizador real (tiktoken_ruby 0.0.18) no M4,
  fora do Rails. Os specs que precisam de banco rodam na CI.
- Rubocop limpo nos arquivos tocados (Ruby 3.4, M4).
