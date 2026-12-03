# Runbook — nome dos contatos antigos das caixas WAHA (#3330)

Contatos criados antes do #3330 podem ter o código interno do WhatsApp no lugar do nome (`...@c.us`,
`...@s.whatsapp.net` ou `...@lid`). A tarefa troca esse código pelo nome da agenda do celular; sem ele, pelo nome do
perfil; sem ele, pelo telefone formatado. Contato novo não precisa dela: já nasce certo.

- Código: `app/services/waha/nomes_antigos.rb`, `lib/tasks/waha_nomes_dos_contatos.rake`.
- Rodar em produção pede OK próprio, **por conta**. Nunca por console ou `rails runner`.
- O runner `.github/scripts/ops_ssm_rake.sh` tem lista fechada de tarefas e esta **ainda não está nela**. Incluir é um PR
  à parte, com o workflow da tarefa.

## Quem entra

Só o contato cujo nome é **igual** ao código que o conector guardou nele mesmo. Nome escrito por pessoa nunca é igual, e
a igualdade é conferida de novo na hora de gravar, com o contato travado.

## Passo a passo

1. **Prévia** (não grava; consulta a agenda e o perfil no WAHA, com pausa entre um contato e outro):

   ```bash
   ACCOUNT_ID=1 bundle exec rails waha:nomes_dos_contatos
   ```

2. **Gravar um lote** (50 contatos, 2 segundos entre eles). Comece com um lote pequeno e confira na tela:

   ```bash
   ACCOUNT_ID=1 APPLY=1 LOTE=5 bundle exec rails waha:nomes_dos_contatos
   ```

3. Repita até `contatos na conta` parar de cair. Sobram os pulados, com o motivo.

Cada troca dispara o `contact_updated` da conta, como uma edição na tela: automações e webhooks que escutam esse evento
rodam. Confira se a conta tem algum antes de gravar.

## O que a saída diz

Só ids, situação e motivo. Nunca nome nem telefone.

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

```bash
ACCOUNT_ID=1 DESFAZER=1 bundle exec rails waha:nomes_dos_contatos
```

```bash
ACCOUNT_ID=1 DESFAZER=1 APPLY=1 bundle exec rails waha:nomes_dos_contatos
```

Depois do desfazer, o contato que mandar mensagem nova recebe o nome outra vez: é a regra normal da caixa, não a tarefa.

Para voltar tudo, desfaça **antes** de reverter o PR: a tarefa sai junto com o código. Repita até `contatos na conta` parar
de cair; cada rodada devolve um lote.
