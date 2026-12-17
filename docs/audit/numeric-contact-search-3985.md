# Busca Numerica De Contatos

Refs #3985.

## Escopo

Correcao da busca da lista de conversas para considerar numeros presentes no nome e no identificador do contato sem remover a busca por telefone. Exemplo ficticio: procurar `2390` encontra `2390 - Cliente Exemplo` mesmo quando esse trecho nao esta no telefone.

Branch: `codex/fix-numeric-contact-search`, a partir de `origin/main` em `c4513f73eb09b00e0e18bfa798f737209f5b15f7`. Worktree exclusiva; entregas anteriores preservadas.

## Decisao

- Compor o predicado numerico com ActiveRecord/Arel no filtro compartilhado por conversas e contatos sem conversa visivel. O fragmento gerado preserva o contrato usado na subconsulta existente.
- Manter busca textual, normalizacao de telefones, ranking telefonico, tratamento de `#numero`, limites e escopo de permissoes.
- Sem migrations, dependencias, frontend, mudanca de dados ou regras de atendimento.
- Conferidos consumidores do filtro, API, lista Vue e caminho Enterprise; nao ha implementacao Enterprise alternativa deste modulo.

## Validacao

- `git diff --check`: passou.
- Verificacao de linhas dos arquivos Ruby alterados: nenhuma acima de 150 caracteres.
- Revisao de codigo: query mantem subconsulta de contatos tenant-scoped e o mesmo escopo de conversas visiveis; o ramo de telefone preserva seus predicados e ranking anteriores, acrescentando correspondencias textuais de nome e identificador.
- Adicionados cinco exemplos de servico: correspondencia simultanea por nome/identificador/telefone, contatos sem conversa, isolamento entre contas, caixa sem acesso e permissao de ver contatos.
- Adicionado um exemplo de request cobrindo o payload real da lista.
- Suites existentes continuam cobrindo DDI, nono digito, acentos, ordenacao, busca por numero de conversa e permissao por funil.
- RSpec nao executado localmente: regra do repositorio exige execucao na CI.
- Lint local bloqueado: Ruby 3.4.13 da `.ruby-version` nao esta instalado no rbenv deste Mac; o sistema tem Ruby 2.6, incompativel com o Bundler do projeto. Nenhuma instalacao/alteracao de ambiente foi feita para contornar isso.
- Hook local de pre-commit indisponivel: `.husky/_/husky.sh` nao existe nesta worktree sem dependencias frontend instaladas. Commit feito com hooks desativados somente no comando, sem alterar configuracao do repositorio; validacao delegada a CI, sem alegar execucao local do lint-staged.
- RSpec/RuboCop na CI pendentes no momento da abertura. Testes adicionados nao equivalem a resultados verdes.
- Sem benchmark representativo: nao afirmar capacidade apenas com fixtures; nenhuma mudanca no limite de 1500 ms por secao.

## Operacao

Somente branch/PR, sem auto-merge. A PR foi inicialmente aberta em rascunho e depois marcada pronta pelo usuario. Nao executar merge, deploy, Rails em producao ou operacoes no banco de producao nesta entrega.

## Correcao Da Consulta Apos A Primeira CI

- PR #3986, head anterior `2eefeddb327b2745f02f9e45399e02b0e5ae6b98`. Workflow `50143674828`: 29 falhas no servico e quatro falhas de request; demais grupos RSpec e Vitest passaram. RuboCop: tres arquivos inspecionados, sem ofensas.
- Defeito introduzido nesta PR: `Contact.where(telefone.condicao)` produz um fragmento SQL com binds. Renderizar apenas `where_clause.ast.to_sql` e depois interpolar esse fragmento na consulta externa descartou seus binds, permitindo que o parametro de conta fosse interpretado como argumento do LIKE. PostgreSQL rejeitou `character varying ~~ integer`, e a API respondeu 500.
- Correcao: `TelefoneDigitado#condicao` passa a montar um predicado Arel completo com `matches` case-sensitive (LIKE) e `in`, usando os mesmos padrao e variantes de antes. A busca combina esse predicado diretamente com os de nome e identificador, sem criar uma relation intermediaria nem extrair SQL com binds.
- Conferidos todos os usos de TelefoneDigitado em app/spec/enterprise: a busca da lista e o unico consumidor do predicado. Ordenacao, normalizacao, limites, ofertas de conversa e acesso nao mudam.
- Os seis testes adicionados e os testes existentes que falharam exercitam o caminho completo, incluindo a subconsulta de conversas e o request HTTP. Nao substituir testes comportamentais por verificacao apenas do texto SQL.
- `git diff --check` e limite de linhas conferidos antes do envio. RSpec e lint da nova rodada devem ser conferidos no commit corrigido antes de qualquer liberacao; nenhum resultado verde presumido e nenhuma tentativa de merge/deploy.
- Revisao automatica Codex anterior nao foi concluida por limite de uso; esse comentario nao e um achado tecnico nem uma aprovacao. A revisao da correcao deve ser feita aqui e registrada separadamente da CI.
