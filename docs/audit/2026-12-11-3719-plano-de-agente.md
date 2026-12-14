# #3719 PR 1 — plano por conta e agente, preços por instalação, contas atuais (11/12/2026)

## Decisões

- **Tarefa rake, não data migration**, para gravar o plano das contas atuais (decisão 4 da #3719):
  `autonomia:planos_de_agente:contas_atuais`. Motivos: é escrita em banco de produção e pede o OK do Rodrigo à parte
  do deploy; tem prévia (sem `APLICAR=1` nada é gravado) e saída só com contagens; é idempotente e pode rodar de novo.
  O deploy sozinho não muda nenhuma conta: sem plano, `Contratados::Gratis` segue a regra de antes.
- **Liberação = plano OU marca do super admin** até a página do plano (PR 5). O formulário da conta espelha a marca
  no plano dos contratados ao salvar. Na dúvida, a conta não pausa.
- **Sem plano, quem já contratou segue com o padrão do código** (R$ 197,00 e 7 dias), não com a configuração da
  instalação: mudar o preço antes da tarefa não mexe em ninguém. Quem ainda não contratou vê o preço da instalação.
- **Oferta**: o Agente de Cotação nasce com a oferta desligada; os contratados, ligada (o catálogo já os oferece hoje).
- **Para o PR 3**: `Insurance::Config.enable_for!/disable_for!` ainda não espelham no plano `agente_de_cotacao`. Quando
  `enabled?` passar a ler o plano, o espelho precisa entrar junto, senão desligar a Cotação no super admin não desliga
  a conta liberada pela tarefa.

## Validação

- `rubocop` nos arquivos do PR (Ruby 3.4.13 do maccluster-tools): sem ofensas.
- rspec só no CI (regra do repositório). Revisões: `/code-review` (high) e Codex; achados corrigidos no mesmo PR.
