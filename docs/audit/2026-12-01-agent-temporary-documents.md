# Anexos temporarios do simulador e finalidade dos materiais

## Escopo aprovado

- Uma PR, sem merge, deploy, migracao, env nova ou mudanca de instrucao de cliente.
- PDF no clipe do simulador e dado do turno, nao aprendizado compartilhado.
- Documento transacional individual nao pode alimentar o conhecimento geral.
- Usar somente testes existentes, sem chamadas pagas de IA.

## Decisoes

- Reutilizar o endpoint account-scoped e a fila temporaria do teste.
- Reutilizar o contrato documents do Answerer e o enquadramento de dados nao
  confiaveis do PromptBuilder, como no atendimento real.
- O navegador envia nome e data-url; o servidor valida formato, quantidade,
  bytes reais e assinatura PDF. A extracao ocorre no worker com pdf-reader,
  dependencia existente; sem OCR ou rasterizacao.
- Maximo 2 PDFs, total 5 MB, 20 paginas por arquivo e texto limitado pelo
  MAX_DOCUMENT_CHARS existente. Arquivo ilegivel ou protegido nao gera
  resposta inventada nem nova tentativa automatica.
- O pedido expira no Redis conforme o TTL existente de 30 minutos. Nao cria
  Source, KnowledgeEntry, ActiveStorage, conversa ou mensagem.
- Aprendizado continua em O que sabe. O clipe nao oferece mais aprender.
- knowledge_scope e uma classificacao separada da qualidade tecnica, na mesma
  chamada existente da revisora. private_transaction resulta em needs_resend,
  motivo fixo e resumo vazio. Resposta sem classificacao valida fica
  needs_review. O gate existente do retrieval e do Construtor continua unico.
- Tabelas, politicas, formularios em branco e exemplos anonimizados nao sao
  documentos transacionais individuais. Nao ha heuristica pelo nome do arquivo.
- Fontes antigas nao sao reclassificadas automaticamente.
- Rails e Sentry filtram o campo documents inteiro, incluindo nomes e bytes.
- Contrato e permissoes de fotos, contas fora da Fase 2 e cotacao preservados.

## Validacao local

- pnpm install --frozen-lockfile --ignore-scripts --prefer-offline: concluido,
  sem mudanca de dependencias ou lockfile.
- Suite existente de agentes, API e stores: 2297 testes aprovados, zero falhas.
  Apenas expectativas/casos existentes adaptados; nenhum spec novo criado.
- pnpm i18n:fork:check: 57 catalogos, EN/PT_BR e parametros cobertos.
- ESLint dos arquivos JS/Vue alterados: sem erros.
- pnpm guia:build e pnpm guia:check: mapa atualizado, zero telas sem explicacao.
- Ruby -c no novo validador: sintaxe valida; nao equivale a teste Rails.
- RSpec local indisponivel: a main exige Ruby 3.4.13, ausente neste Mac.
  O Ruby do sistema e 2.6 e nao foi usado para iniciar Rails.

## Pendencias de CI

- RSpec existente de playground, revisao de material, fontes e filtros.
- Gerar os formatos da API pelo artefato de diagnostico do workflow existente
  caso o check de formatos detecte a mudanca de parametros/linhas.
- Nenhum teste funcional real ou pago foi realizado nesta entrega.

Sem dado de cliente, prompt completo, nome de arquivo real, documento, token,
segredo ou credencial neste registro.
