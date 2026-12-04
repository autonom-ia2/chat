# Runbook — nome dos contatos antigos das caixas WAHA (#3330)

Contatos criados antes do #3330 podem ter o código interno do WhatsApp no lugar do nome (`...@c.us`,
`...@s.whatsapp.net` ou `...@lid`). A tarefa troca esse código pelo nome da agenda do celular; sem ele, pelo nome do
perfil; sem ele, pelo telefone formatado. Contato novo não precisa dela: já nasce certo.

- Código: `app/services/waha/nomes_antigos.rb`, `lib/tasks/waha_nomes_dos_contatos.rake`.
- Workflow: `.github/workflows/ops-waha-nomes-dos-contatos.yml` (runner `.github/scripts/ops_ssm_rake.sh`).
- Rodar em produção pede OK próprio, **por conta**. Nunca por console ou `rails runner`.

## Quem entra

Só o contato cujo nome é **igual** ao código que o conector guardou nele mesmo. Nome escrito por pessoa nunca é igual, e
a igualdade é conferida de novo na hora de gravar, com o contato travado.

## Passo a passo

1. **Commit em produção.** Pegue o SHA do último deploy com sucesso do stack:

   ```bash
   gh run list --repo autonom-ia2/chat --workflow deploy-hub2you-blue-green.yml --status success -L 1 --json headSha -q '.[0].headSha'
   ```

   Para o outro stack, `deploy-autonomia-blue-green.yml`. O workflow para se o container estiver em outro commit.

2. **Prévia** (não grava; consulta a agenda e o perfil no WAHA, com 2 segundos entre um contato e outro):

   ```bash
   gh workflow run ops-waha-nomes-dos-contatos.yml --repo autonom-ia2/chat --ref main -f stack=hub2you -f account_id=<ID> -f mode=dry_run -f lote=50 -f expected_sha=<sha>
   ```

3. **Gravar um lote.** Comece com um lote pequeno e confira na tela:

   ```bash
   gh workflow run ops-waha-nomes-dos-contatos.yml --repo autonom-ia2/chat --ref main -f stack=hub2you -f account_id=<ID> -f mode=apply -f lote=5 -f expected_sha=<sha> -f confirm_production=true
   ```

4. Repita até `contatos na conta` parar de cair. Sobram os pulados, com o motivo.

Cada troca dispara o `contact_updated` da conta, como uma edição na tela: automações e webhooks que escutam esse evento
rodam. Confira se a conta tem algum antes de gravar.

O workflow só roda a partir da `main`, no ambiente `production`, e entra na fila do deploy do stack. Se já houver um deploy
esperando nessa fila, este workflow toma o lugar dele: confira antes. Enquanto a rodada não termina, mesmo a prévia segura o
deploy e a volta de versão do stack. O lote vai de 1 a 200, para caber no prazo.

## O que a saída diz

O log do GitHub é público e mostra só os totais: quantos contatos a conta tem para acertar e o resumo por situação e motivo.
A linha de cada contato, com o id, a situação e o motivo, e qualquer erro inesperado ficam no arquivo do servidor. O caminho
dele, em `/var/log/chatwoot-ops/`, aparece no log do GitHub. Nome e telefone não são escritos em nenhum dos dois pela tarefa.

| situação | o que é |
|---|---|
| `trocar` / `trocado` | na prévia, seria trocado / foi trocado. O motivo diz de onde veio o nome |
| `pulado (motor_sem_resposta)` | o WAHA não respondeu; o contato continua na próxima rodada |
| `pulado (sessao_fora)` | três falhas seguidas na mesma caixa: ela sai desta rodada |
| `pulado (<Classe>)` | o contato não pôde ser gravado por outro motivo |
| `mantido (nome_mudou)` | alguém trocou o nome depois; fica como está |
| `devolver` / `devolvido` | no desfazer, seria devolvido / foi devolvido |

## Como desfazer

O nome anterior fica em `additional_attributes['waha_nome_anterior']` de cada contato trocado. O desfazer devolve só quem
ainda está com o nome que a tarefa pôs.

Prévia:

```bash
gh workflow run ops-waha-nomes-dos-contatos.yml --repo autonom-ia2/chat --ref main -f stack=hub2you -f account_id=<ID> -f mode=dry_run -f lote=50 -f desfazer=true -f expected_sha=<sha>
```

Gravar:

```bash
gh workflow run ops-waha-nomes-dos-contatos.yml --repo autonom-ia2/chat --ref main -f stack=hub2you -f account_id=<ID> -f mode=apply -f lote=50 -f desfazer=true -f expected_sha=<sha> -f confirm_production=true
```

Depois do desfazer, o contato recebe o nome outra vez quando chega ou sai mensagem nova: é a regra normal da caixa, não a
tarefa.

Para voltar tudo, desfaça **antes** de reverter o PR: a tarefa sai junto com o código. Repita até `contatos na conta` parar
de cair; cada rodada devolve um lote.
