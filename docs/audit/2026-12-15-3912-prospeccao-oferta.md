# #3912 — a oferta da Prospecção (15/12/2026)

A Prospecção ganha a oferta da Cotação (#3719): 7 dias grátis e, para continuar, o OK em R$ 47,00 por mês. Mesma
base: `Autonomia::PlanoDeAgente`, `PrecosDosAgentes`, `Contratados::Gratis`, `PlanosDeAgente::Cobranca`. Nenhum segundo
sistema de plano ou cobrança.

## Decisões do Rodrigo (15/12, na Issue)

1. Flag de oferta por conta, só administrador. Começa nas contas de teste 16 e 18.
2. Quem já tem a Prospecção ligada fica liberado sem cobrança (plano `legado`).
3. Sem OK no fim dos 7 dias, só as buscas novas pausam. Listas, empresas achadas, envio ao funil e exportação continuam.
4. Sem limite novo de buscas.
5. R$ 47,00 por mês (4.700 centavos), 7 dias, BRL, oferta desligada na instalação.

## Decisões de implementação

- **PR 1.** A chave do plano é `prospeccao`. Sem agente, o começo dos dias é o do plano (`gratis_desde`, ou a criação
  dele no plano liberado das contas atuais); sem plano, os dias não contam. A marca do super admin
  (`autonomia_prospecting_enabled`) passa a ser também a liberação sem cobrança, como a da Cotação; o plano acompanha
  por `Prospecting::Liberacao` (botão da conta e aba "Agentes cobrados").
  - Ligar a marca não cria plano (a marca basta). Tirar a marca de uma conta sem plano, ou só com o plano `legado` sem
    aceite, apaga esse plano e tira a Prospecção da conta, como antes do #3912 (achado do /code-review: senão o
    "Disable" do super admin deixaria a conta em pausa em vez de tirar a página). Com um plano começado (oferta ou
    "Começar plano"), só a liberação sai e a conta segue o plano.
  - As contas atuais: a tarefa `autonomia:planos_de_agente:contas_atuais` grava o plano `legado` liberado. Em produção,
    o SQL do runbook `docs/runbooks/cobranca-dos-agentes.md` (prévia só leitura e gravação em `BEGIN` sem `COMMIT`),
    pela Orquestração, com o OK do Rodrigo.

## Validação

- rubocop nos arquivos tocados: sem ofensas. rspec só na CI.
- `node scripts/check-fork-i18n.mjs` e `node scripts/guide-map/check.mjs`: em dia.
