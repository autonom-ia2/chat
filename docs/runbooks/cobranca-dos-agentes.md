# Cobrança dos agentes: o preço 0 da instalação (#3719)

Decisão do Rodrigo de 12/12/2026: preço 0 em `AUTONOMIA_PRECOS_DOS_AGENTES` é **"Só enquanto zerado"**.

- **Enquanto o preço de um agente está em 0:** a conta que começa grava o plano com preço 0 e fica sem cobrança. O plano conta como liberado: sem contagem, sem pausa e sem janela de aceite.
- **Quando o super admin salva a configuração com o preço saindo do 0:** `Autonomia::PlanosDeAgente::SaidaDoZero` passa todos os planos daquele agente com preço 0, liberados inclusive, para o preço e os dias grátis da instalação daquele momento. Também grava `gratis_desde` = agora, então os dias grátis contam dali. Isso roda no save do Rails, na mesma transação.
- **Planos com preço maior que 0 não mudam.**

## Onde mudar o preço: a página "Preços dos agentes"

No super admin, em Configurações, a página **Preços dos agentes** (`/super_admin/precos_dos_agentes`) tem uma linha por agente cobrado: o preço por mês em reais, os dias grátis (de 0 a 3650) e a oferta. Campo vazio volta ao padrão do código. Ela grava pelo model (`InstallationConfig#save`), então a saída do 0 roda sozinha. Mudar o JSON pela página de código do super admin também grava pelo model, mas sem validar os valores.

Quando o envio tira o preço de algum agente do 0, a página não grava de primeira. Antes, mostra quantas contas sem cobrança passam a ter o preço novo, quantas delas estão liberadas e os dias grátis a partir de hoje. A conta é a mesma da prévia abaixo. Só o "Salvar e aplicar" dessa prévia grava.

Se o Redis estiver fora na hora de salvar, os preços ficam gravados, mas o cache não é limpo. A página avisa: quando o Redis voltar, salve de novo.

## Quem paga no mês: a página "Cobrança do mês"

No super admin, em Configurações, a página **Cobrança do mês** (`/super_admin/cobranca_do_mes?mes=2026-12`) mostra uma linha por conta e agente com aceite que vale no mês, lida do registro de aceites até o fim do mês (horário de Brasília):

- **Pagando:** aceitou e cobra a partir de um dia até o fim do mês (mês cheio a partir desse dia).
- **Parada, mês já pago:** parou pagando e atende até um dia deste mês ou depois.
- **Nos dias grátis com aceite:** aceitou e só começa a pagar depois do fim do mês. É o que entra no mês seguinte.

Ficam de fora a conta liberada, o preço 0, quem parou nos dias grátis e quem já estava em pausa o mês inteiro. Os totais vêm por agente. "Baixar CSV" traz as mesmas linhas, com `;` entre colunas, vírgula nos centavos e acentos que o Excel abre.

## O plano de uma conta: a aba "Agentes cobrados"

Na página da conta, a aba **Agentes cobrados** mostra o plano de cada agente: preço, dias grátis, grátis desde, liberação, origem, a situação de hoje e o histórico de aceites. O preço gravado não muda por ela. As ações:

- **Começar plano a R$ X:** grava o plano com o preço que vale pela regra de hoje. A conta que nunca contratou pega o da instalação; a que já usava, o padrão.
- **Liberar sem cobrança / Tirar a liberação:** o mesmo caminho do campo da conta (marca e plano juntos). Liberar uma conta pausada traz o agente de volta na hora. Tirar a liberação pode pausar na hora, se os dias grátis já acabaram sem aceite.
- **Parar a cobrança:** a mesma janela que o administrador da conta vê. A linha do registro grava "Super admin: nome · e-mail", e o cliente vê esse nome no histórico dele.
- O Agente de Cotação tem também o bloqueio. A Prospecção (#3912) tem as mesmas ações; liberar e tirar a liberação passam pela marca da Prospecção (`Prospecting::Liberacao`), a mesma do botão da conta. Tirar a liberação de uma conta sem plano, ou só com o plano `legado` das contas atuais, tira a Prospecção da conta, como antes; com um plano começado (oferta ou "Começar plano"), a conta passa a seguir o plano.

## Quando usar o SQL abaixo

Em dois casos:

- a configuração foi alterada **fora do Rails**, por exemplo num UPDATE direto em `installation_configs`. Nesse caso o passo da saída do 0 não rodou, e os planos com preço 0 seguem sem cobrança;
- uma conta contratou no mesmo instante em que o super admin salvou a saída do 0. É uma corrida estreita: a contratação leu o 0 ainda em cache e gravou o plano depois da troca. Por isso, depois de tirar um preço do 0, rode a prévia: com o agente fora do 0, ela deve voltar sem nenhuma linha.

Em produção, isso passa pela Orquestração e precisa do OK do Rodrigo.

O SQL recebe três variáveis do psql. Os valores saem da página "Preços dos agentes" do super admin:

- `agente`: por exemplo, `seguro_viagem_universal`;
- `preco`: em centavos, maior que 0;
- `dias`: os dias grátis.

### 1. Prévia (só leitura)

```sql
-- psql -v agente=seguro_viagem_universal -f previa.sql
BEGIN READ ONLY;

SELECT agente, liberado, count(*) AS planos_com_preco_zero
FROM autonomia_planos_de_agente
WHERE agente = :'agente' AND preco_mensal_centavos = 0
GROUP BY agente, liberado
ORDER BY liberado;

ROLLBACK;
```

### 2. Aplicar (BEGIN sem COMMIT)

O arquivo não tem COMMIT, então `psql -f` sozinho desfaz tudo no fim. Leia a conferência e, se estiver certa, rode `COMMIT;` na mesma sessão, com `psql` interativo e `\i aplicar.sql`.

```sql
-- psql -v agente=seguro_viagem_universal -v preco=29700 -v dias=7
-- \i aplicar.sql
BEGIN;

UPDATE autonomia_planos_de_agente
SET preco_mensal_centavos = :preco::integer,
    dias_gratis = :dias::integer,
    gratis_desde = now() AT TIME ZONE 'UTC',
    updated_at = now() AT TIME ZONE 'UTC'
WHERE agente = :'agente'
  AND preco_mensal_centavos = 0
  AND :preco::integer > 0
  AND :dias::integer >= 0
RETURNING account_id, agente, liberado, preco_mensal_centavos, dias_gratis;

-- Conferência: tem que dar 0.
SELECT count(*) AS ainda_com_preco_zero
FROM autonomia_planos_de_agente
WHERE agente = :'agente' AND preco_mensal_centavos = 0;
```

Os horários ficam em UTC, como o Rails grava (colunas sem fuso). Rodar de novo não muda nada, porque não sobra plano com preço 0.

## As contas que já usam a Prospecção (#3912)

Decisão 2 do Rodrigo (15/12/2026): a conta que já tem a Prospecção ligada pelo super admin fica liberada sem cobrança. Ela ganha o plano da Prospecção com origem `legado`, liberado, sem começo dos dias grátis. Nada muda para ela: sem faixa, sem pausa e sem cobrança. Sem esse plano a conta já é tratada como liberada (a marca do super admin vale como liberação), então rodar antes ou depois do deploy não muda o que ela vê. O plano só registra a liberação, como na Cotação.

A tarefa `autonomia:planos_de_agente:contas_atuais` faz o mesmo para todos os agentes cobrados. Em produção não se roda tarefa do Rails: use o SQL abaixo, pela Orquestração e com o OK do Rodrigo. A prévia só lê; a escrita é outro passo.

### 1. Prévia (só leitura)

```sql
-- psql -f previa-prospeccao.sql
BEGIN READ ONLY;

SELECT count(*) FILTER (WHERE p.id IS NULL) AS novos,
       count(*) FILTER (WHERE p.id IS NOT NULL) AS ja_existiam
FROM accounts a
LEFT JOIN autonomia_planos_de_agente p ON p.account_id = a.id AND p.agente = 'prospeccao'
WHERE lower(coalesce(a.internal_attributes->>'autonomia_prospecting_enabled', '')) NOT IN ('', 'false', 'f', '0', 'off');

ROLLBACK;
```

### 2. Gravar (BEGIN sem COMMIT)

Só depois do deploy do PR 1 do #3912: antes dele, o botão do super admin não espelha a marca no plano. O preço e os dias são os do padrão do código (R$ 47,00 e 7 dias), como a tarefa grava. O arquivo não tem COMMIT: leia o `RETURNING` e a conferência e, se estiverem certos, rode `COMMIT;` na mesma sessão (`psql` interativo, `\i gravar-prospeccao.sql`). Rodar de novo não grava nada: o plano que já existe fica como está.

```sql
BEGIN;

-- As contas ficam travadas até o COMMIT, como na tarefa (`ContasAtuais` trava a conta e relê a marca): o super admin
-- que tirar a marca no meio espera, e o plano nunca nasce liberado para uma conta que acabou de perder a marca.
WITH elegiveis AS (
  SELECT a.id
  FROM accounts a
  WHERE lower(coalesce(a.internal_attributes->>'autonomia_prospecting_enabled', '')) NOT IN ('', 'false', 'f', '0', 'off')
  FOR UPDATE
)
INSERT INTO autonomia_planos_de_agente
  (account_id, agente, preco_mensal_centavos, moeda, dias_gratis, gratis_desde, liberado, liberado_em, origem, created_at, updated_at)
SELECT e.id, 'prospeccao', 4700, 'BRL', 7, NULL, true, now() AT TIME ZONE 'UTC', 'legado',
       now() AT TIME ZONE 'UTC', now() AT TIME ZONE 'UTC'
FROM elegiveis e
ON CONFLICT (account_id, agente) DO NOTHING
RETURNING account_id, agente, liberado, origem;

-- Conferência: tem que dar 0 (toda conta com a marca tem o plano).
SELECT count(*) AS sem_plano
FROM accounts a
LEFT JOIN autonomia_planos_de_agente p ON p.account_id = a.id AND p.agente = 'prospeccao'
WHERE lower(coalesce(a.internal_attributes->>'autonomia_prospecting_enabled', '')) NOT IN ('', 'false', 'f', '0', 'off')
  AND p.id IS NULL;
```
