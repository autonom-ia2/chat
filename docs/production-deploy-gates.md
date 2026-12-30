# Gates de deploy blue-green

Os deploys de produção das stacks Autonom.ia e Hub2You disparam
automaticamente em push na `main` **exceto** quando o push só altera
`.github/**`, `docs/**` ou arquivos `*.md`: mudança de workflow ou
documentação não consome a janela de rollback. Rollback continua
exclusivamente manual.

**Exceção:** `lib/operator_guide/**` (conhecimento do Guia da Plataforma),
`lib/central_de_ajuda/**` (Central de Ajuda), `config/onboarding/**` (trilha de
onboarding) e `app/**/*.md` (manuais que os agentes leem, como
`app/services/autonomia/insurance/quote_agent/instrucoes/`) são lidos pela aplicação em
runtime. Mesmo sendo `.md`/`.yml`, mudança nessas pastas **dispara** deploy;
sem isso, um PR que só atualiza o Guia nunca chegaria a produção (#486).

O filtro é `on.push.paths` com padrões avaliados em ordem (o último que casa
decide): `**`, `.*`, `.*/**`, `!.github/**`, `!docs/**`, `!*.md`, `!**/*.md`,
`app/**/*.md`, `lib/operator_guide/**`, `lib/central_de_ajuda/**`, `config/onboarding/**`. `paths-ignore` não aceita
reinclusão com `!`, por isso a troca.

Desde #995, alterações somente em `scripts/instagram_testers/session-manager.mjs`,
`browser-operations.mjs`,
`tests/instagram_testers/**` e `tests/qa/instagram-automation/**` também não
disparam AWS. Essas duas fontes são instaladas separadamente na VPS; os testes
não mudam a aplicação publicada. A exclusão é específica: o publisher Ruby,
wrappers SSH, módulos compartilhados e demais arquivos continuam disparando
o deploy. Um push misto com mudança na aplicação também dispara normalmente.
Desde #1180, `scripts/instagram_testers/runtime/vps/release/**` (a ferramenta de
release da VPS, executada só no Mac do operador) também fica fora; o restante de
`runtime/vps/` continua disparando AWS de forma conservadora.
O teste `tests/instagram_testers/deploy-paths_test.py` verifica as duas stacks
e a preservação do deploy manual, rollback, manuais e dependências.

Para executar um dos workflows à mão, o operador precisa:

1. selecionar a branch `main`;
2. escolher `deploy` ou `rollback`;
3. marcar `confirm_production=true`;
4. ter a vez dada pela sessão Orquestração (regra em [processo-de-release.md](processo-de-release.md#deploy-manual)).

O Environment `production` **não tem regra de proteção** (sem revisor, sem restrição de branch: conferido em
09/10/2026). A restrição à `main` vem da condição `if: github.ref == 'refs/heads/main'` dos jobs. Por decisão do
Rodrigo (09/10/2026, #1173), o controle do disparo manual é de processo, não de revisor obrigatório.

Workflows:

```text
.github/workflows/deploy-autonomia-blue-green.yml
.github/workflows/deploy-hub2you-blue-green.yml
```

Histórico: a política manual entrou no PR #213 (2026-07-23), foi revertida para
deploy automático em push na `main` pelo PR #230 (2026-07-28) e voltou a ser
manual no PR #275 (2026-09-02), como pré-requisito do upgrade Chatwoot 4.17.1
(#274): o rollback blue-green tem um degrau só, então merge e deploy precisam
ser decisões separadas. Com as duas stacks em 4.17.1 (2026-09-03), o deploy
automático em push voltou, agora com `paths-ignore` para workflow e docs. Em
2026-09-19 o filtro virou `paths` para reincluir o Guia e a trilha (#486).

Regra operacional que permanece: a instância N-2 é terminada 5 minutos após
cada deploy bem-sucedido, logo só existe um degrau de rollback por stack. Antes
de um deploy com migration, tirar snapshot manual do RDS, até o snapshot automático
do próprio deploy ser ligado (#2024, [migrations-em-lote.md](migrations-em-lote.md)).

O corpo blue-green, as verificações de saúde e o rollback permanecem
inalterados. Esta política separa a aprovação de merge da decisão operacional de
alterar AWS, ECR, EC2, ALB e SSM.

Onde moram as variáveis de ambiente de produção, e o que não pode sumir delas:
[production-env-secrets.md](production-env-secrets.md).

## Cache do build

Cada stack guarda o cache das camadas no pacote privado `ghcr.io/autonom-ia2/chat-build-cache`, com a sua tag: `hub2you`
(#4069) e `autonomia` (#4274). Fica fora da AWS para não pagar armazenamento nem saída: medido em 30/12, cada deploy
baixava cerca de 1,7 GB do ECR. Usa `type=registry` e `mode=max`. O modo `max` guarda também as etapas intermediárias do Dockerfile:
medido em 25/09, o `bundle install` da etapa `pre-builder` levava cerca de 19 dos 24 minutos do build porque o modo
`min` (cache do GitHub) não o guardava. O cache do GitHub não serve para isso: o repositório já passa do limite de
10 GB, e o modo `max` despejaria o cache dos testes a cada push; além disso, PR de fork lê esse cache.

O pacote é do repositório privado `autonom-ia2/chat-build-cache`, e o acesso deste repositório é dado em
"Manage Actions access", com papel Write. PR de fork não grava nele, porque o token dele é só de leitura. O conteúdo sai
deste repositório, que é público, e não leva segredo. O deploy não depende dele: sem
resposta em 1 min, o build vai direto pelo ECR; se falhar ou passar do teto de 20 min, repete
sem ele; e a gravação roda depois que a imagem foi publicada, enquanto a green sobe, com teto de 5 min. O `buildcache` do ECR é só
reserva de leitura: ninguém o grava mais, e a regra das 10 últimas imagens o apaga poucos deploys depois da troca. Daí em
diante, a segunda tentativa é um build sem cache, de 16 a 27 min, e a green espera por ela. O armazenamento desse registro
é grátis hoje, e o GitHub avisa um mês antes se passar a cobrar.
A segunda tentativa usa um builder novo, e o antigo é apagado (#4274, #4276). O builder da primeira guarda camadas que
ainda viriam do pacote: com o GitHub Packages bloqueado no meio do build, repetir no mesmo builder falhou no ensaio de
30/12. O teto é de 20 min para as duas caberem nos 60 que a green espera. Um build legítimo que passe disso é refeito do
zero: em 937 deploys do Hub2You, 4 passaram, e o mais longo levou 27 min.
No primeiro deploy de um stack com a tag nova, o passo "Check the private build cache" falha sem parar o deploy, porque o
cache ainda não existe, e o build usa o ECR.
Voltar atrás: reverter o PR do stack; o primeiro deploy pode ser lento se o `buildcache` do ECR já tiver saído.

A etapa das gems é refeita quando `Gemfile`/`Gemfile.lock` mudam e também quando muda uma camada anterior a ela. A
imagem `node:24-alpine` não é fixada por digest, então uma republicação dela invalida o cache das gems mesmo com o
Gemfile igual. O ganho de ~19 minutos vale para a maior parte dos deploys, não para todos.

A regra "manter as últimas 10 imagens" do ECR conta também as partes sem tag de cada imagem: na prática sobram cerca de 5
versões por SHA. O rollback blue-green troca o target group e não depende delas; o redeploy manual de uma versão antiga
sim. As tags do ECR são mutáveis nas duas contas.

O checkout usa `persist-credentials: false`: o `.git` entra no contexto do build (o Dockerfile roda `git rev-parse HEAD`), e sem isso o token do checkout ficaria numa camada cacheada.

Voltar ao comportamento anterior: `cache-from`/`cache-to` com `type=gha`, `mode=min` e os escopos antigos
(`chatwoot-autonomia-prod-linux-amd64` e `chatwoot-autonomia-hub2you-linux-amd64`).


## Fonte das imagens-base do Dockerfile

Os blue/green não reescrevem mais as linhas `FROM` para o registry público da AWS.
O Dockerfile versionado é a fonte de verdade e usa as imagens oficiais de Ruby/Node via
Docker Hub. O ECR privado de cada stack continua sendo o destino da imagem final; essa mudança não altera
autenticação, tags, SSM, EC2, ALB ou rollback.

Motivo operacional: em 29/09/2026 o deploy Autonom.ia do SHA
`585712e44ae2f083a86f2ede4bc8608cf954e199` falhou antes de criar o green porque
`public.ecr.aws` respondeu HTTP 429 (`Data limit exceeded`) para Ruby/Node. Um retry
reproduziu a mesma causa. No gate Linux do mesmo release, o Dockerfile original foi
construído com sucesso via `docker.io` usando os mesmos digests das imagens-base:
Ruby `5bdfa2312f3f0bc9bd077e954c943652155a093db228af978873ff92389300d3` e
Node `ebfe2f90462722a7a4de65e91990e97fe0d401c70e0e762c5b53302f905ec1c1`.

Rollback desta política: restaurar explicitamente a reescrita de registry nos workflows.
Isso não altera uma imagem já implantada; afeta somente builds futuros.
