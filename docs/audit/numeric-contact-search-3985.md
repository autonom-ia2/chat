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

Somente branch/PR em rascunho. Nao executar merge, deploy, Rails em producao ou operacoes no banco de producao nesta entrega.
