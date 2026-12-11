# #3727 — a instrução da voz por orçamento (Voz::Orcamento no lugar do CabeNoLive)

PR 1 da arquitetura da instrução de voz, aprovada pelo Rodrigo em 11/12/2026 ("aprovo tudo!! Precisamos fechar isso.").

## Decisões

- **Ordem do orçamento:** fixo da voz (nunca sai) > instrução (curada ou crua) > memória do cliente (até 2.000 tokens à
  frente das mensagens) > mensagens escritas (o que sobrar). A base de conhecimento continua fora (consultar_base).
- **Peça inteira:** mensagem inteira, da mais antiga; peça de memória inteira, da menos recente (o que o cliente contou
  antes desta conversa, as ligações e notas desta conversa, os dados do pedido, o estado da conversa).
- **A instrução só encolhe em último caso**, do fim do maior bloco, em fronteira de parágrafo; num parágrafo longo
  (tabela, lista), em fronteira de linha. Nunca no meio de uma linha. Uma instrução de uma linha só, sem quebra,
  sai inteira (a voz delega tudo ao backend, que a tem inteira).
- **Teto:** 16.384 − 64 (margem, #3714) − 1.000 (reserva do desenho). A reserva não foi medida: se os acréscimos da
  ligação não contam no teto das instruções, ela pode cair para 0.
- **Registro:** `instrucao_da_voz` no meta de toda call do Live (não só das cortadas): origem (curada ou crua), se
  coube, tokens por seção (instrução, memória, mensagens, fixo, reserva, total) e quanto saiu de cada seção, em
  tokens. Sem texto. Substitui a marca `instrucao_do_live_cortada` do #3720.
- `Voz::Instrucao.cabe?` (#3723) passa a contar em tokens. Com #3720 e #3723 juntos, ela lia `CabeNoLive::TETO`, que o
  #3720 removeu: este PR conserta a junção.

## Validação

- `spec/services/autonomia/agents/voz/orcamento_spec.rb`: 12/12 com o tokenizador real (tiktoken_ruby 0.0.18) no M4,
  fora do Rails. Os specs que precisam de banco rodam na CI.
- Rubocop limpo nos arquivos tocados (Ruby 3.4, M4).
