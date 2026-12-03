-- #3363: medir a lista de conversas com e sem fixadas, antes do merge. Só leitura.
-- Rodar numa conta grande, trocando :conta pelo número dela (no psql: \set conta 123).
-- A tabela conversas_fixadas ainda não existe em produção: os ids fixados entram como literais, que é como o Rails os
-- manda (ele lê os ids antes, pelo índice de conta e pessoa, e monta o IN com eles).
-- Consulta da aba "Todas", status aberto, de quem administra a conta: é a que ordena mais linhas.

BEGIN TRANSACTION READ ONLY;
SET LOCAL statement_timeout = '15s';

-- Quantas conversas a ordenação percorre.
SELECT count(*) AS abertas FROM conversations WHERE account_id = :conta AND status = 0;

-- 5 e 200 conversas abertas das mais antigas: o pior caso, porque hoje estariam na última página.
SELECT string_agg(id::text, ',') AS cinco
FROM (SELECT id FROM conversations WHERE account_id = :conta AND status = 0 ORDER BY last_activity_at LIMIT 5) antigas \gset
SELECT string_agg(id::text, ',') AS duzentas
FROM (SELECT id FROM conversations WHERE account_id = :conta AND status = 0 ORDER BY last_activity_at LIMIT 200) antigas \gset

-- A: hoje, e também depois do merge para quem não fixou nada.
EXPLAIN (ANALYZE, BUFFERS)
SELECT conversations.* FROM conversations
WHERE conversations.account_id = :conta AND conversations.status = 0
ORDER BY conversations.last_activity_at DESC, conversations.id DESC
LIMIT 25 OFFSET 0;

-- B: quem fixou 5.
EXPLAIN (ANALYZE, BUFFERS)
SELECT conversations.* FROM conversations
WHERE conversations.account_id = :conta AND conversations.status = 0
ORDER BY conversations.id IN (:cinco) DESC, conversations.last_activity_at DESC, conversations.id DESC
LIMIT 25 OFFSET 0;

-- C: quem fixou 200, bem acima do uso esperado.
EXPLAIN (ANALYZE, BUFFERS)
SELECT conversations.* FROM conversations
WHERE conversations.account_id = :conta AND conversations.status = 0
ORDER BY conversations.id IN (:duzentas) DESC, conversations.last_activity_at DESC, conversations.id DESC
LIMIT 25 OFFSET 0;

-- D e E: o mesmo, na ordenação por data de criação. Aqui existe índice na ordem (account_id, status, created_at): D pode
-- parar cedo, e E ordena tudo. É o pior caso de fixar.
EXPLAIN (ANALYZE, BUFFERS)
SELECT conversations.* FROM conversations
WHERE conversations.account_id = :conta AND conversations.status = 0
ORDER BY conversations.created_at DESC, conversations.id DESC
LIMIT 25 OFFSET 0;

EXPLAIN (ANALYZE, BUFFERS)
SELECT conversations.* FROM conversations
WHERE conversations.account_id = :conta AND conversations.status = 0
ORDER BY conversations.id IN (:cinco) DESC, conversations.created_at DESC, conversations.id DESC
LIMIT 25 OFFSET 0;

ROLLBACK;

-- Como ler: B e C devem ter o plano de A (mesmo acesso, "Sort Method: top-N heapsort"), com tempo próximo. E deve ficar
-- perto de B, porque ordena as mesmas linhas. O que preocupa é B, C ou E bem acima de A na mesma conta.
