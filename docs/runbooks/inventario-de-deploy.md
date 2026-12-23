# Inventário de deploy (modelo)

A sessão Orquestração Deploy só assume a fila de um projeto depois que este inventário existir **no repositório do
próprio projeto** (decisão do Rodrigo em 10/10/2026, ao estender a orquestração a todos os projetos). Copie este
arquivo, preencha a coluna do projeto e mande o PR. Campo sem resposta conhecida fica "a confirmar". Não chute.

| Campo | O que responder | chat2you (exemplo) |
|---|---|---|
| Como sobe | o que dispara o deploy e onde ele roda | push na `main` → `deploy-hub2you-blue-green.yml` e `deploy-autonomia-blue-green.yml` (blue-green, dois stacks) |
| O que não dispara | caminhos ignorados pelo deploy | `.github/**`, `docs/**`, `*.md` e outros nas negações do filtro `paths` dos dois workflows |
| Rollback | comando ou job exato e quanto tempo leva | job `rollback` do mesmo workflow (volta ao target group anterior); só a instância imediatamente anterior é mantida |
| Migrations | quando rodam e se há volta | no `deploy.sh` da instância green, antes da troca de tráfego; blue e green usam o mesmo banco, então a migration precisa servir aos dois; só aditivas sem o Rodrigo (`docs/processo-de-release.md`) |
| Acesso à produção | como ler e escrever no banco e nos logs | só `psql` via SSM; nunca `rails runner`/`console` |
| Segredos e env | onde ficam (nome, nunca valor) | parâmetro SSM `/chatwoot/prod/env` de cada stack |
| Compartilha com | o que outro projeto também usa (VPS, banco, rede, imagem base) | a confirmar |
| Fila | painel e rótulos | Issue #1237, rótulos `fila:*` e `hotfix` |
| Testes que travam | o que precisa estar verde antes do merge | `testes.yml` (12 nós de RSpec + 2 de Vitest, checks `RSpec` e `Vitest`), lint, Guia/Central |
| Quem aprova o quê | o que fica com o Rodrigo | tabela "Quem decide o quê" em `docs/processo-de-release.md` |

## Logs dos containers (#2103)

- **Onde ficam.** A instância green manda os logs do `chatwoot-web`, do `chatwoot-worker` e das migrations para o
  CloudWatch Logs, no log group `/chatwoot/prod/app` de cada stack (hub2you e autonomia). Classe Infrequent Access,
  retenção de 30 dias. O log group e a permissão de escrita da role da EC2 são infraestrutura, mantida pela Orquestração;
  o workflow só configura o Docker (`/etc/docker/daemon.json` no user-data da green, driver `awslogs`).
- **Nome do stream.** `<nome do container>/<ID do container>`, por exemplo `chatwoot-web/3f2a…`. Cada novo container
  (restart, deploy) abre um stream novo.
- **Na instância.** `docker logs` e `journalctl -u chatwoot-web.service` continuam funcionando (o Docker 25 guarda um
  cache local mesmo com outro driver).
- **Como consultar.** CloudWatch → Logs Insights, escolher `/chatwoot/prod/app` na região da stack. Exemplo:

  ```
  fields @timestamp, @logStream, @message
  | filter @logStream like "chatwoot-web/" and @message like "ERROR"
  | sort @timestamp desc
  | limit 100
  ```

- **Rollback.** Reverter o PR do #2103. A próxima green sobe sem o `daemon.json` e volta ao driver padrão (`json-file`).
  A instância que já está no ar não muda até o próximo deploy.
- **Se a permissão faltar.** O container não sobe na green, o health check falha e a blue segue no ar.

## Swap e métrica de memória (#3741)

- **O que a green ganha.** Swap de 2 GB em `/swapfile` (`vm.swappiness=10`), criado no começo do user-data, antes dos
  contêineres. E o CloudWatch Agent, que publica `mem_used_percent` e `swap_used_percent` a cada 60 s no namespace
  `Chatwoot/Host`: uma série por `InstanceId` (blue e green separadas) e uma sem dimensão, contínua entre deploys.
- **Permissão.** A role da EC2 precisa da `CloudWatchAgentServerPolicy` (declarada no `ec2.tf` das duas stacks). Sem
  ela o agente sobe, recebe AccessDenied e não publica nada; o deploy segue.
- **Se falhar.** Nem o swap nem o agente derrubam o deploy: o user-data registra `AVISO #3741` no
  `/var/log/cloud-init-output.log` e segue como antes.
- **Na instância.** `swapon --show`, `free -m`, `sysctl vm.swappiness` e
  `/opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl -a status`.
- **Como consultar.** CloudWatch → Metrics → `Chatwoot/Host`, na região da stack. Para a semana de medição, a série sem
  dimensão com a estatística Maximum.
- **Rollback.** Reverter o PR do #3741; a próxima green sobe sem swap e sem agente. A policy sai com
  `aws iam detach-role-policy` na role da EC2 de cada stack.

## Máquinas esquecidas e zona da green (#4064)

- **Máquinas esquecidas.** O workflow `Chatwoot EC2 EBS Cost Guard` roda a cada 12 h no Hub2You e termina a máquina do
  stack parada há mais de 24 h que não é a atual nem a de rollback. Tudo é relido antes de cada máquina, e ela só sai
  se a leitura der certo: com erro, deploy ou rollback nas últimas 2 h, produção congelada, ou os dois ponteiros iguais
  ou vazios, a limpeza para ali. Para guardar uma máquina parada de propósito, ponha nela a etiqueta `Guardar`.
- **Ligar o limpador.** O workflow está desativado no GitHub desde 21/10/2026 e o merge não o liga. Com OK do Rodrigo:
  `gh workflow enable chatwoot-ebs-cost-guard.yml`. Antes, confira a lista:
  `gh workflow run chatwoot-ebs-cost-guard.yml -f mode=inventory` (também só roda com ele ligado).
- **Zona da green (só Hub2You).** O parâmetro SSM `/chatwoot/prod/blue-green/green-subnet-id` define a sub-rede das
  próximas greens. Sem ele, a green nasce na sub-rede da blue. A sub-rede precisa ser pública e a zona precisa estar
  ligada no balanceador. O ideal é a zona do banco; se o banco voltar em outra zona, troque o parâmetro.
- **Voltar atrás.** Apague o parâmetro e a próxima green segue a blue. Sub-rede que não está
  ligada no balanceador é ignorada, com aviso no deploy.

## Trocar o `SECRET_KEY_BASE` (#2670)

Além das sessões e dos tokens assinados de sempre, o `SECRET_KEY_BASE` gera o segredo da assinatura do passo "webhook"
da Automação livre (`Autonomia::Automacao::SegredoDoWebhook`, doc `docs/automacao/G13-webhook.md`). Trocar a chave
troca o segredo de **todas** as automações com webhook, nas duas stacks: os sistemas de fora passam a recusar os
envios até receberem o segredo novo. Antes de trocar, avisar os administradores das contas com o passo e combinar a
janela; depois, cada administrador lê o segredo novo na tela do passo e atualiza o sistema de fora.
