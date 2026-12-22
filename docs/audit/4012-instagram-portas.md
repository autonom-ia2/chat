# Portas de entrada do Direct do Instagram

Issue: #4012 (épico #4008).

## PR 1: tabela, modelo e chave (sem efeito)

- Tabela nova `instagram_portas`, vazia: uma linha por caixa para as perguntas prontas, uma para o link e uma por anúncio.
- Modelo `Instagram::Porta`. Nada escreve nem lê a tabela ainda, e nada é enviado à Meta.
- Chave da conta `instagram_portas_de_entrada`, desligada, na posição 24 da `feature_flags_ext_3` (`1 << 23 = 8388608`), só da
  plataforma (`hidden` e `chatwoot_internal`), como a `eco_do_whatsapp_sem_autor`.
- `Autonomia::ExclusaoDaConta` passa a apagar as portas da conta em lote.

## Decisões da coordenação (21/12/2026)

- Ordem: tabela, perguntas, link com QR Code, anúncio. A Meta só reconhece quem é novo pelo link quando a conta tem perguntas
  prontas publicadas. A chave só pode ser ligada com o link no ar.
- `Channel::Instagram#subscribe!` não muda: no login do Instagram, os avisos são escolhidos no painel do app da Meta.
- Um link por Instagram, no endereço `ig.me`. A mensagem do anúncio nasce desligada.

## Além da lista de colunas do desenho

Três colunas que as telas do desenho pedem, para não abrir outra migration: `arroba` (o aviso de que o @ mudou mostra o link
antigo), `sugestao` (o texto da IA sem apagar o do dono) e `tentativas` (o suporte aparece na segunda falha).

## Voltar

Desligar a chave. A tabela pode ficar: o código anterior não a conhece. O `down` a apaga.

## Validação

- Rubocop 1.75.6 nos arquivos alterados. RSpec, `Migrations do lote` e o resto da suíte só na CI.
