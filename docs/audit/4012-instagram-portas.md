# Portas de entrada do Direct do Instagram

Issue: #4012 (épico #4008).

## PR 1: tabela, modelo e chave (sem efeito)

- Tabela nova `instagram_portas`, vazia: uma linha por caixa para as perguntas prontas, uma para o link e uma por anúncio.
- Modelo `Instagram::Porta`. Nada escreve nem lê a tabela ainda, e nada é enviado à Meta.
- Chave da conta `instagram_portas_de_entrada`, desligada, na posição 24 da `feature_flags_ext_3` (`1 << 23 = 8388608`), só da
  plataforma (`hidden` e `chatwoot_internal`), como a `eco_do_whatsapp_sem_autor`.
- `Autonomia::ExclusaoDaConta` passa a apagar as portas da conta em lote.

## PR 2: perguntas prontas no Direct

- Parte "Trazer conversas" no canal do Instagram, com as telas aprovadas em 22/12/2026. Só aparece com
  `canal_conectado_novo` e `instagram_portas_de_entrada`; sem a chave, a API responde 404 e o conferente diário não faz nada.
- Nada vai para o Instagram sem o toque de quem edita a caixa. Conferir só anota. Publicar troca tudo o que está lá, então o
  conjunto anterior é guardado como veio e "Voltar para as de antes" o devolve igual.
- Publicação num job, com novas tentativas em 1 min, 5 min, 30 min, 2 h e 6 h, e depois a conferência diária (09:40 UTC).
- Recusa do Instagram: a IA escreve versões mais curtas; na segunda recusa, a tela leva ao suporte.
- Recusada, com as de antes ainda no Instagram: a tela diz que elas continuam lá e oferece "Tirar do Instagram". O toque lê o que está no ar, mostra quais saem e só então tira; antes de apagar, lê outra vez e, se trocaram, mostra as novas sem apagar nada (vale também para "Tirar" sem recusa). O estado fica `recusada`, com o texto da pessoa e as versões curtas; as que saíram viram o outro conjunto, sem tomar o lugar da cópia do que era do dono. Sem coluna nova.
- Não relemos o Instagram depois de publicar: a resposta de sucesso vale, e a conferência diária pega divergência.
- O toque na pergunta já virava mensagem (`instagram_events_job.rb#postback`); só ganhou teste.
- Guia: explica o caminho e não faz pela pessoa (`Instagram::Portas::Perguntas::SO_NA_TELA_DO_GUIA` e `FORA_DO_GUIA`), então
  as rotas ficam fora dos arquivos de formatos.
- Histórico de auditoria: mostrar, trocar e tirar gravam `instagram_ready_questions`.

## As perguntas prontas saíram (22/12/2026)

- Decisão do Rodrigo: tudo por conversa, sem pergunta pronta. O que o PR 2 trouxe saiu inteiro: a parte "Trazer conversas",
  as rotas, os dois jobs e a rotina diária, os serviços, os textos e o bloco do Guia. A chave nunca chegou a ser ligada por
  este trabalho.
- Ficam a tabela `instagram_portas`, o modelo e a chave 24, desligada, que guarda a posição das seguintes. Sem migration.
- Fica o teste do toque numa pergunta pronta: o dono pode criar as dele no próprio Instagram, e o toque segue virando mensagem.
- O link com QR Code e o anúncio não seguem por esta chave.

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
- PR 2: Vitest nos 5 specs tocados (102 testes), `check-fork-i18n`, mapa do Guia em dia, prints da tela real nos dois temas,
  computador e celular. A Meta não foi chamada: o contrato dela está coberto só por teste com resposta simulada.
