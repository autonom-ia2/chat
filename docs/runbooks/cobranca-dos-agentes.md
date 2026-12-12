# Cobrança dos agentes: o preço 0 da instalação (#3719)

Decisão do Rodrigo de 12/12/2026: preço 0 em `AUTONOMIA_PRECOS_DOS_AGENTES` é **"Só enquanto zerado"**.

- **Enquanto o preço de um agente está em 0:** a conta que começa grava o plano com preço 0 e fica sem cobrança. O plano conta como liberado: sem contagem, sem pausa e sem janela de aceite.
- **Quando o super admin salva a configuração com o preço saindo do 0:** `Autonomia::PlanosDeAgente::SaidaDoZero` passa todos os planos daquele agente com preço 0, liberados inclusive, para o preço e os dias grátis da instalação daquele momento. Também grava `gratis_desde` = agora, então os dias grátis contam dali. Isso roda no save do Rails, na mesma transação.
- **Planos com preço maior que 0 não mudam.**

## Onde mudar o preço: a página "Preços dos agentes"

No super admin, em Configurações, a página **Preços dos agentes** (`/super_admin/precos_dos_agentes`) tem uma linha por agente cobrado: o preço por mês em reais, os dias grátis (de 0 a 3650) e a oferta. Campo vazio volta ao padrão do código. Ela grava pelo model (`InstallationConfig#save`), então a saída do 0 roda sozinha. Mudar o JSON pela página de código do super admin também grava pelo model, mas sem validar os valores.

Quando o envio tira o preço de algum agente do 0, a página não grava de primeira. Antes, mostra quantas contas sem cobrança passam a ter o preço novo, quantas delas estão liberadas e os dias grátis a partir de hoje. A conta é a mesma da prévia abaixo. Só o "Salvar e aplicar" dessa prévia grava.

Se o Redis estiver fora na hora de salvar, os preços ficam gravados, mas o cache não é limpo. A página avisa: quando o Redis voltar, salve de novo.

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
