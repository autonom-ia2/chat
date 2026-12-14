#!/bin/bash
# Lado da máquina da demo do kit de demo em tela real (#2140). Quem chama é o bin/demo: por ssh, ou direto quando a
# demo roda no mesmo Mac. O nome do arquivo ficou de quando a demo só subia no M2; hoje ela sobe no m2 ou no m4 (#2965).
# Tudo aqui age só dentro da demo <slug>: pasta /Users/Shared/chat2you-demos/<slug>,
# banco chatwoot_kitdemo_<slug>, Redis e portas gravados em demo.env. Runbook: docs/runbooks/demo-tela-real.md.
set -euo pipefail

cmd=${1:?comando}
slug=${2:?slug}
shift 2

RAIZ=/Users/Shared/chat2you-demos
L=$RAIZ/$slug
KIT=$L/kit
# Em qual máquina este script está (o bin/demo manda em DEMO_ONDE). Só para as mensagens.
ONDE=${DEMO_ONDE:-m2}
PG_HOST=127.0.0.1
PG_PORT=55432
PREFIXO_BANCO=chatwoot_kitdemo_
# Role própria da demo: dona do banco, sem superuser, sem CREATEDB e sem CREATEROLE. O Rails e o `bin/demo psql`
# entram com ela; só o kit (criar e apagar banco e role, extensões) usa o postgres.
PREFIXO_ROLE=kitdemo_
PREFIXO_SNAPSHOT=/Users/Shared/maccluster-workspaces/chat2you/
ESPERA_RAILS_SEGUNDOS=900
ESPERA_VITE_SEGUNDOS=120
# Demo com o motor WAHA (prova ponta a ponta das ligações, #3557): o `bin/demo variaveis` grava aqui um arquivo 0600
# com estes nomes, e só estes. O Rails e o Sidekiq leem os valores no próprio ambiente (CARREGAR_CHAVES), nunca pelo
# argv, e o kit nunca imprime valor. Demo com o arquivo sobe também o Sidekiq: sem ele, o `call.status` do motor não
# vira toque e os tempos da passagem não correm. WAHA_STATUS_WEBHOOK_HMAC_KEY: sem ela o /webhooks/waha_status recusa
# todo aviso do motor (401). CHATWOOT_BASE_URL: o endereço do painel visto de dentro do container do motor, para o
# conector de mensagens (sem ela vale o FRONTEND_URL, localhost, que lá dentro é o próprio container).
VARIAVEIS=$L/variaveis
PERMITIDAS='WAHA_API_URL WAHA_API_KEY WAHA_RICH_NATIVE_ENGINES C2Y_CALLS_WS_SECRET WAHA_STATUS_WEBHOOK_HMAC_KEY CHATWOOT_BASE_URL'
ESPERA_SIDEKIQ_SEGUNDOS=10
# Processos que só a demo com o arquivo de variáveis sobe, sem porta (o grupo gravado decide se estão vivos): o Sidekiq
# e, quando o código da demo traz o bin/ponte_de_voz (agente de IA nas ligações, #3530), a ponte de voz.
PROCESSOS_DO_MOTOR='sidekiq voz'
# Os únicos crons do config/schedule.yml que a demo liga (lib/demo_crons.rb), cada um uma vez ao subir o Sidekiq: a
# capacidade do motor (sem ela a chave das ligações recusa com "motor sem ligações") e a varredura do toque perdido.
CRONS_DA_DEMO='waha_engine_capabilities_refresh_job,waha_ligacoes_fim_do_toque_job'

falha() { echo "demo[$slug]: $*" >&2; exit 1; }

case "$slug" in
  '' | *[!a-z0-9-]* | -* | *-) falha "slug inválido" ;;
esac
[ ${#slug} -le 30 ] || falha "slug longo demais"
ROLE=${PREFIXO_ROLE}${slug//-/_}
# em_uso (mesmo arquivo que o bin/demo usa no Mac de onde é chamado)
# shellcheck source=script/demo/comum.sh
source "${BASH_SOURCE[0]%/*}/comum.sh" || falha "não carreguei comum.sh"
# T, R, N, PGBIN e REDISBIN: onde ficam as ferramentas (o mesmo arquivo que o bin/demo usa para conferir a máquina)
# shellcheck source=script/demo/ferramentas.sh
source "${BASH_SOURCE[0]%/*}/ferramentas.sh" || falha "não carreguei ferramentas.sh"

carregar_estado() {
  [ -f "$L/demo.env" ] || falha "demo não existe no $ONDE ($L/demo.env). Rode: bin/demo up $slug"
  # Sem `source`: o arquivo é lido como dado (chave=valor), nunca executado.
  local chave valor
  while IFS='=' read -r chave valor; do
    case "$chave" in
      SLUG) SLUG=$valor ;; SNAP) SNAP=$valor ;; BASE_SHA) BASE_SHA=$valor ;; ORIGEM) ORIGEM=$valor ;;
      DB) DB=$valor ;; RAILS_PORT) RAILS_PORT=$valor ;; VITE_PORT) VITE_PORT=$valor ;; REDIS_PORT) REDIS_PORT=$valor ;;
      *) falha "chave desconhecida no demo.env: $chave" ;;
    esac
  done < "$L/demo.env"
  # Porta vazia ou com letra chegaria ao lsof e ao redis-cli com efeito não verificado: recusa antes.
  local porta
  for porta in "${RAILS_PORT:-}" "${VITE_PORT:-}" "${REDIS_PORT:-}"; do
    case "$porta" in
      '' | *[!0-9]*) falha "porta inválida no demo.env ('$porta'); confira $L/demo.env" ;;
    esac
  done
  # SNAP decide o que o apagar remove: tem de ser <prefixo><id>/src, com id sem "/" e sem começar por ".".
  case "${SNAP:-}" in */src) ;; *) falha "SNAP vazio ou sem /src no demo.env ('${SNAP:-}')" ;; esac
  snapshot_valido "${SNAP%/src}"
  [ "$SLUG" = "$slug" ] || falha "demo.env é de outra demo ($SLUG)"
  [ "$DB" = "${PREFIXO_BANCO}${slug//-/_}" ] || falha "demo.env aponta para outro banco ($DB)"
  # Demo em remoção (banco e snapshot desta máquina já apagados): só deixa terminar.
  if [ -f "$L/apagado-no-m2" ]; then
    case "$cmd" in
      apagar | fechar | descer | estado) ;;
      *) falha "demo em remoção: rode bin/demo down $slug --apagar" ;;
    esac
  fi
}

# O Ruby da demo é o do .ruby-version do próprio snapshot, o código que ela roda, e não o da worktree que chamou: a
# worktree pode ter mudado depois do up (#3557). Só quem roda Ruby chama; estado, existe, fechar e o apagar de um
# snapshot que já sumiu seguem sem ele.
exigir_ruby() {
  [ -z "$R" ] || return 0
  local versao
  versao=$(< "$SNAP/.ruby-version") || falha "não li $SNAP/.ruby-version; sem ele não sei qual Ruby usar"
  ruby_valido "$versao"
  usar_ruby "$versao"
  [ -x "$R/bin/ruby" ] || falha "falta o Ruby $versao do MacCluster neste Mac ($R/bin/ruby)"
}

psql_demo() { "$PGBIN/psql" -X -h "$PG_HOST" -p "$PG_PORT" -U postgres -v ON_ERROR_STOP=1 "$@"; }
psql_da_role() { "$PGBIN/psql" -X -h "$PG_HOST" -p "$PG_PORT" -U "$ROLE" -v ON_ERROR_STOP=1 "$@"; }

# Erro do psql para tudo: nunca vira "role não existe".
role_existe() {
  local saida
  saida=$(psql_demo -d postgres -Atc "SELECT 1 FROM pg_roles WHERE rolname = '$ROLE'") ||
    falha "não consegui consultar o Postgres ($PG_HOST:$PG_PORT); não sei se a role $ROLE existe"
  [ "$saida" = "1" ]
}

# Cria (se faltar) a role sem privilégio e o banco dono dela, e as extensões do db/schema.rb como postgres
# (CREATE EXTENSION de algumas exige superuser; o schema:load depois só encontra "já existe").
criar_banco_e_role() {
  local ext lista
  if ! role_existe; then
    psql_demo -d postgres -c "CREATE ROLE \"$ROLE\" LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS" \
      > /dev/null || falha "não criei a role $ROLE"
  fi
  if ! banco_existe "$DB"; then
    "$PGBIN/createdb" -h "$PG_HOST" -p "$PG_PORT" -U postgres -O "$ROLE" "$DB" || falha "não criei o banco $DB"
  fi
  exigir_ruby
  lista=$("$R/bin/ruby" "$KIT/extensoes.rb" "$SNAP/db/schema.rb") || falha "não li as extensões do db/schema.rb"
  # Linha "<extensão> [<schema>]": o Rails 8 grava o schema junto (pg_catalog.plpgsql), e cria a extensão nele.
  local esquema sql
  while IFS=' ' read -r ext esquema; do
    [ -n "$ext" ] || continue
    case "$ext" in *[!a-z0-9_]*) falha "extensão com nome inesperado: $ext" ;; esac
    case "$esquema" in *[!a-z0-9_]*) falha "schema com nome inesperado na extensão $ext: $esquema" ;; esac
    sql="CREATE EXTENSION IF NOT EXISTS \"$ext\""
    [ -z "$esquema" ] || sql="$sql SCHEMA \"$esquema\""
    psql_demo -d "$DB" -c "$sql" > /dev/null || falha "não criei a extensão $ext"
  done <<< "$lista"
}

# Erro do psql (Postgres fora, autenticação) para tudo: nunca vira "banco não existe".
banco_existe() {
  local saida
  saida=$(psql_demo -d postgres -Atc "SELECT 1 FROM pg_database WHERE datname = '$1'") ||
    falha "não consegui consultar o Postgres ($PG_HOST:$PG_PORT); não sei se o banco $1 existe"
  [ "$saida" = "1" ]
}

# SNAP, DB e as portas vêm do demo.env (carregar_estado). Ambiente limpo (env -i): nenhuma variável do shell
# entra. E-mail vai para uma porta morta (sem SMTP_ADDRESS o Rails usaria sendmail, que entrega de verdade) e a
# Cloud API do WhatsApp também. O Sidekiq não roda na demo: job enfileirado não executa.
# Os interruptores da instalação (CRM_KANBAN, AUTONOMIA_PACOTES, CRM_CALENDAR_MEETINGS, AUTONOMIA_AGENTS e
# INSURANCE_QUOTING) sobem ligados. O da Cotação (#3704) também só abre a porta: a conta é marcada pelo seed da demo
# (`Autonomia::Insurance::Config.enable_for!`). O dos agentes tem padrão `true` nas duas produções (infra/*/variables.tf) e só abre a porta da
# instalação: o `up` não marca a conta. A marca (autonomia_agents_enabled nos atributos internos) vem do arquivo de
# seed da demo que precisa da tela, rodado com `bin/demo seed`. Sem o interruptor o painel recebe "false" e a rota
# dos agentes volta para o início (#2991).
# As chaves (SECRET_KEY_BASE e as do Active Record) nunca passam pelo argv, que qualquer usuário vê no `ps`: o
# bash abaixo lê cada uma do arquivo 0600 em $L/chaves e exporta no próprio ambiente, que o processo herda.
# Arquivo ausente ou vazio para tudo. O `env` final aceita VAR=valor antes do comando (DEMO_FLAG=... no flag).
# O arquivo de variáveis da demo ($VARIAVEIS) entra do mesmo jeito, linha a linha, só com nomes de PERMITIDAS (o
# gravar_variaveis já conferiu; aqui a lista vale de novo para arquivo mexido à mão). Só no Rails e no Sidekiq, que
# chamam com COM_VARIAVEIS=$VARIAVEIS: pnpm install (e os scripts das dependências), migrate, seed e prints não
# recebem o segredo.
# Rails e Vite sobem por `ruby bin/rails` e `ruby bin/vite`, os binstubs do próprio app (quem chama já está em
# $SNAP), e não por `bundle exec rails|vite`: o `bundle exec` procura o lançador da gem no bin/ do Ruby
# compartilhado, e esse lançador pode não existir (M4, 12/11/2026: "bundler: command not found: vite"). O binstub
# carrega o Bundler e acha o executável dentro da gem.
# shellcheck disable=SC2016
CARREGAR_CHAVES='set -euo pipefail
ler() { local v; v=$(< "$DEMO_CHAVES/$1") || exit 1; [ -n "$v" ] || { echo "chave vazia: $1" >&2; exit 1; }; printf %s "$v"; }
SECRET_KEY_BASE=$(ler secret) || exit 1
ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY=$(ler enc_p) || exit 1
ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY=$(ler enc_d) || exit 1
ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT=$(ler enc_s) || exit 1
export SECRET_KEY_BASE ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY
export ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT
unset DEMO_CHAVES
if [ -f "$DEMO_VARIAVEIS" ]; then
  while IFS= read -r linha || [ -n "$linha" ]; do
    case "$linha" in "" | "#"*) continue ;; esac
    nome=${linha%%=*}
    ok=false
    for permitida in $DEMO_PERMITIDAS; do [ "$nome" != "$permitida" ] || ok=true; done
    $ok || { echo "arquivo de variáveis com nome fora da lista; rode bin/demo variaveis de novo" >&2; exit 1; }
    export "$nome=${linha#*=}"
  done < "$DEMO_VARIAVEIS"
fi
unset DEMO_VARIAVEIS DEMO_PERMITIDAS linha nome ok permitida
exec /usr/bin/env "$@"'
# shellcheck disable=SC2153
demo_env() {
  exigir_ruby
  /usr/bin/env -i HOME="$HOME" USER="$USER" LOGNAME="$USER" \
    PATH="$R/bin:$N/bin:/usr/bin:/bin:/usr/sbin:/sbin" LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 \
    GEM_HOME="$L/gems" GEM_PATH="$L/gems:$GEMS_DO_RUBY" \
    BUNDLE_GEMFILE="$SNAP/Gemfile" BUNDLE_IGNORE_CONFIG=1 BUNDLE_FROZEN=true \
    COREPACK_HOME="$T/corepack" COREPACK_ENABLE_NETWORK=0 \
    RAILS_ENV=development RACK_ENV=development NODE_ENV=development DISABLE_SPRING=1 \
    DISABLE_MINI_PROFILER=1 AWS_EC2_METADATA_DISABLED=true DISABLE_SIDEKIQ_ALIVE=true \
    POSTGRES_HOST="$PG_HOST" POSTGRES_PORT="$PG_PORT" POSTGRES_DATABASE="$DB" \
    POSTGRES_USERNAME="$ROLE" POSTGRES_PASSWORD= \
    REDIS_URL="redis://127.0.0.1:$REDIS_PORT/0" REDIS_PASSWORD= \
    DEMO_CACHE_REDIS_URL="redis://127.0.0.1:$REDIS_PORT/1" DEMO_CRONS="$CRONS_DA_DEMO" \
    DEMO_CHAVES="$L/chaves" DEMO_VARIAVEIS="${COM_VARIAVEIS:-}" DEMO_PERMITIDAS="$PERMITIDAS" \
    FRONTEND_URL="http://localhost:$RAILS_PORT" ENABLE_ACCOUNT_SIGNUP=false \
    VITE_RUBY_PORT="$VITE_PORT" VITE_RUBY_HOST=localhost VITE_RUBY_AUTO_BUILD=false \
    VITE_RUBY_DEV_SERVER_CONNECT_TIMEOUT=2 NODE_OPTIONS=--max-old-space-size=4096 \
    WHATSAPP_CLOUD_BASE_URL=http://127.0.0.1:9 CRM_KANBAN_ENABLED=true AUTONOMIA_PACOTES_ENABLED=true \
    CRM_CALENDAR_MEETINGS_ENABLED=true AUTONOMIA_AGENTS_ENABLED=true INSURANCE_QUOTING_ENABLED=true \
    SMTP_ADDRESS=127.0.0.1 SMTP_PORT=9 SMTP_USERNAME= SMTP_PASSWORD= MAILER_SENDER_EMAIL=demo@demo.invalid \
    /bin/bash -c "$CARREGAR_CHAVES" demo_env "$@"
}

# PIDs que escutam na porta, em ESCUTA. O lsof roda sem -w: código acima de 1 OU qualquer linha no stderr conta como
# "porta ocupada" e para tudo (medido em 23/10: em operação normal o stderr sai vazio). Nunca vira "porta livre".
# O resultado vai em variável, não em $(...): falha dentro de um subshell não pararia o script.
escutando() {
  local saida codigo=0 erro
  erro=$(/usr/bin/mktemp "${TMPDIR:-/tmp}/demo-porta.XXXXXX") || falha "mktemp falhou; não sei quem escuta na porta $1"
  [ -n "$erro" ] && [ -f "$erro" ] || falha "mktemp falhou; não sei quem escuta na porta $1"
  saida=$(/usr/sbin/lsof -t -iTCP:"$1" -sTCP:LISTEN 2> "$erro") || codigo=$?
  if [ "$codigo" -gt 1 ] || [ -s "$erro" ]; then
    /usr/bin/head -3 "$erro" >&2
    /bin/rm -f "$erro"
    falha "lsof falhou ou avisou na porta $1 (saída $codigo); conto como porta ocupada e não sigo"
  fi
  /bin/rm -f "$erro"
  ESCUTA=$saida
}

escuta() { escutando "$1"; [ -n "$ESCUTA" ]; }

# Um processo pelo PID: PROC_GRUPO, PROC_INICIO (lstart) e PROC_COMANDO; tudo vazio se ele não existe.
# Erro do ps ou do awk para tudo (nunca vira "processo não existe").
ler_processo() {
  local tabela linha pid d1 d2 d3 d4 d5
  # Formato fixo do lstart: o mesmo locale e fuso ao gravar (lancar) e ao conferir (grupo_da_demo).
  tabela=$(LC_ALL=C TZ=UTC /bin/ps -ww -axo pid=,pgid=,lstart=,command=) || falha "ps falhou; não sei quem é o processo $1"
  linha=$(printf '%s\n' "$tabela" | /usr/bin/awk -v p="$1" '$1 == p') || falha "awk falhou lendo o ps"
  PROC_GRUPO='' PROC_INICIO='' PROC_COMANDO=''
  [ -n "$linha" ] || return 0
  read -r pid PROC_GRUPO d1 d2 d3 d4 d5 PROC_COMANDO <<< "$linha"
  PROC_INICIO="$d1 $d2 $d3 $d4 $d5"
}

# Cada servidor da demo roda num grupo de processos próprio. O lancar grava o PGID (pids/<nome>.pgid) e o instante
# em que o líder nasceu (pids/<nome>.inicio). O grupo só é "da demo" se o líder ainda existe, nasceu nesse instante
# e o comando dele é exatamente o que o lancar executou (comparação de texto, sem regex). PGID solto por reboot ou
# morte e depois reaproveitado por outro processo não confere: GRUPO fica vazio, ninguém recebe sinal e a porta
# decide. GRUPO_SITUACAO: sem-registro | confere | nao-confere. GRUPO_GRAVADO: o PGID do arquivo (ou vazio).
grupo_da_demo() {
  local nome=$1 pgid inicio
  GRUPO=''
  GRUPO_GRAVADO=''
  if [ ! -f "$L/pids/$nome.pgid" ]; then
    GRUPO_SITUACAO=sem-registro
    return 0
  fi
  [ -f "$L/pids/$nome.inicio" ] ||
    falha "pids/$nome.pgid sem pids/$nome.inicio: o $nome subiu por uma versão anterior do kit, que não grava o" \
      "início do processo. Pare à mão (passo a passo em docs/runbooks/demo-tela-real.md, 'Demo de kit antigo')" \
      "e depois apague $L/pids/$nome.pgid"
  pgid=$(/bin/cat "$L/pids/$nome.pgid") || falha "não li pids/$nome.pgid"
  inicio=$(/bin/cat "$L/pids/$nome.inicio") || falha "não li pids/$nome.inicio"
  case "$pgid" in '' | *[!0-9]*) falha "pids/$nome.pgid inválido ('$pgid')" ;; esac
  GRUPO_GRAVADO=$pgid
  ler_processo "$pgid"
  if [ "$PROC_GRUPO" = "$pgid" ] && [ "$PROC_INICIO" = "$inicio" ] &&
    [ "$PROC_COMANDO" = "/bin/bash $KIT/no_m2.sh _$nome $slug" ]; then
    GRUPO=$pgid
    GRUPO_SITUACAO=confere
  else
    GRUPO_SITUACAO=nao-confere
  fi
}

# Processos vivos do grupo, em MEMBROS. Se o ps ou o awk falhar, para tudo (nunca vira "grupo morto").
membros_do_grupo() {
  local tabela
  tabela=$(/bin/ps -axo pid=,pgid=) || falha "ps falhou; não sei se o grupo $1 morreu"
  MEMBROS=$(printf '%s\n' "$tabela" | /usr/bin/awk -v g="$1" '$2 == g { print $1 }') ||
    falha "awk falhou; não sei se o grupo $1 morreu"
}

# Confere a porta e deixa GRUPO/GRUPO_SITUACAO prontos para quem chama. Porta livre: ok. Porta ocupada: só segue se
# todos os que escutam estão no grupo confirmado da demo.
porta_nossa_ou_livre() {
  local nome=$1 porta=$2 pid
  grupo_da_demo "$nome"
  escutando "$porta"
  [ -n "$ESCUTA" ] || return 0
  if [ "$GRUPO_SITUACAO" = sem-registro ]; then
    falha "porta $porta ($nome) escutando e a demo não tem pids/$nome.pgid: é processo de fora ou o $nome subiu" \
      "por uma versão anterior do kit. Pare à mão (docs/runbooks/demo-tela-real.md, 'Demo de kit antigo')"
  fi
  for pid in $ESCUTA; do
    ler_processo "$pid"
    [ -n "$GRUPO" ] && [ "$PROC_GRUPO" = "$GRUPO" ] ||
      falha "porta $porta ($nome) ocupada por processo que não é desta demo (pid $pid, grupo ${PROC_GRUPO:-?}," \
        "registro $GRUPO_SITUACAO); não mandei sinal"
  done
}

# Confere que o Redis na porta é o desta demo (dir = $L/redis). Erro do redis-cli para tudo.
redis_da_demo() {
  local saida dir
  saida=$("$REDISBIN/redis-cli" -p "$REDIS_PORT" config get dir) ||
    falha "redis-cli falhou na porta $REDIS_PORT; não sei de quem é esse Redis"
  dir=$(printf '%s\n' "$saida" | /usr/bin/tail -1) || falha "tail falhou lendo o Redis"
  [ "$dir" = "$L/redis" ]
}

# --- checar: antes do snapshot, confirma que banco e portas desta demo estão livres ---
checar() {
  local rails=$1 vite=$2 redis=$3 outro porta
  [ ! -e "$L/demo.env" ] || falha "demo já iniciada"
  DB="${PREFIXO_BANCO}${slug//-/_}"
  if banco_existe "$DB"; then
    falha "o banco $DB já existe sem demo registrada. Confira com o dono antes de apagar."
  fi
  if role_existe; then
    falha "a role $ROLE já existe sem demo registrada. Confira com o dono antes de apagar."
  fi
  local linha codigo
  for outro in "$RAIZ"/*/demo.env; do
    [ -f "$outro" ] || continue
    for linha in "RAILS_PORT=$rails" "REDIS_PORT=$redis"; do
      codigo=0
      /usr/bin/grep -qxF -- "$linha" "$outro" || codigo=$?
      case "$codigo" in
        0) falha "portas $rails/$redis já usadas por ${outro%/*}. Use outro slug." ;;
        1) ;;
        *) falha "grep falhou lendo $outro (saída $codigo); não sei se as portas estão livres" ;;
      esac
    done
  done
  for porta in "$rails" "$vite" "$redis"; do
    ! escuta "$porta" || falha "porta $porta ocupada por outro processo. Use outro slug."
  done
  echo "banco $DB e portas $rails/$vite/$redis livres"
}

# Confere que o snapshot não tem .env nem credencial (no M4 o MacCluster já exclui ignorados e sensíveis).
sem_segredo() {
  local na_raiz em_config
  na_raiz=$(/usr/bin/find "$1" -maxdepth 1 -name '.env*' ! -name '*.example' ! -name '*.sample' ! -name '*.template') ||
    falha "find falhou em $1; não sei se há .env no snapshot"
  em_config=$(/usr/bin/find "$1/config" -maxdepth 1 \( -name 'master.key' -o -name 'credentials*' \)) ||
    falha "find falhou em $1/config; não sei se há credencial no snapshot"
  [ -z "$na_raiz$em_config" ] || { printf '%s\n' "$na_raiz" "$em_config"; falha "snapshot com arquivo de segredo; não sobe"; }
}

# --- clonar-base: cria aqui o diretório do snapshot novo como clone APFS do snapshot chat2you mais recente ---
# Só quando a demo roda num Mac diferente do que chamou o bin/demo (no mesmo Mac, a demo usa o snapshot no lugar).
# O bin/demo completa a cópia com rsync (só a diferença). node_modules vem junto no clone e o pnpm acerta.
# Sem base (nenhum snapshot chat2you com node_modules aqui; no m4 era o caso em 09/12/2026, #3557), o diretório nasce
# vazio: o rsync leva a cópia inteira (o código, sem node_modules: ~25 mil arquivos) e o `pnpm install` do preparar
# instala as dependências aqui, do cache do pnpm desta máquina ou da rede. A base é só um atalho, não um requisito:
# exigir que outra demo já tivesse rodado aqui travava a primeira demo de cada máquina.
clonar_base() {
  local destino=$1 base='' d
  snapshot_valido "$destino"
  [ ! -e "$destino" ] || falha "destino já existe: $destino"
  # Um clone pendente por demo: o anterior tem de ser descartado (ou registrado) antes de outro.
  [ ! -e "$L/clone-pendente" ] ||
    falha "já há um clone pendente desta demo (caminho em $L/clone-pendente); descarte-o antes (o up falho deveria ter feito)"
  # Lista só se houver pasta: com zero snapshots o `ls` do padrão sem casamento falharia e pararia o up.
  local pastas=() candidatos=''
  shopt -s nullglob
  pastas=("$PREFIXO_SNAPSHOT"*/)
  shopt -u nullglob
  if [ ${#pastas[@]} -gt 0 ]; then
    candidatos=$(/bin/ls -td "${pastas[@]}") || falha "não consegui listar os snapshots em $PREFIXO_SNAPSHOT"
  fi
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    d=${d%/}
    if [ -f "$d/.maccluster-workspace.json" ] && [ -f "$d/src/Gemfile" ] && [ -d "$d/src/node_modules" ]; then
      base=$d
      break
    fi
  done <<< "$candidatos"
  # Registro do clone ainda não registrado: só o descartar-snapshot com este mesmo caminho pode apagá-lo.
  printf '%s\n' "$destino" > "$L/clone-pendente"
  mkdir -m 700 "$destino"
  if [ -z "$base" ]; then
    echo "nenhum snapshot chat2you com node_modules no $ONDE para servir de base: o rsync leva a cópia inteira e o pnpm install instala as dependências aqui (mais lento só desta vez)"
    mkdir -p "$destino/src/log" "$destino/src/tmp/pids"
    return 0
  fi
  echo "base no $ONDE: $base (clone APFS)"
  /bin/cp -c -R "$base/src" "$destino/src"
  # Logs, pids, caches e uploads da outra demo não vêm junto.
  /bin/rm -rf "$destino/src/log" "$destino/src/tmp" "$destino/src/storage" "$destino/src/public/vite-dev" \
    "$destino/src/public/vite-test"
  # Nem segredo: o dotenv-rails leria um .env herdado no 1o boot. Some antes de qualquer boot.
  /bin/rm -rf "$destino/src/config/credentials" "$destino/src/config/master.key"
  /bin/rm -f "$destino/src/config/credentials.yml.enc" "$destino/src"/.env "$destino/src"/.env.*
  sem_segredo "$destino/src"
  mkdir -p "$destino/src/log" "$destino/src/tmp/pids"
}

# --- iniciar: grava demo.env e as chaves locais da demo (nunca reaproveita outra demo) ---
iniciar() {
  local snap=$1 base=$2 origem=$3 rails=$4 vite=$5 redis=$6
  checar "$rails" "$vite" "$redis" > /dev/null
  [ -d "$snap" ] || falha "snapshot não chegou ao $ONDE: $snap"
  case "$snap" in */src) ;; *) falha "snapshot sem /src: $snap" ;; esac
  snapshot_valido "${snap%/src}"
  # O clonar-base já cria estas pastas; quando a demo usa o snapshot no lugar (mesmo Mac), elas nascem aqui.
  mkdir -p "$snap/log" "$snap/tmp/pids"
  mkdir -p "$L/redis"
  # Chaves nascem 0600 numa pasta 0700 (umask antes do openssl, não chmod depois).
  (umask 077 && mkdir -p "$L/chaves") || falha "não criei $L/chaves"
  chmod 700 "$L/chaves"
  umask 077
  /usr/bin/openssl rand -hex 64 > "$L/chaves/secret"
  for k in enc_p enc_d enc_s; do /usr/bin/openssl rand -hex 16 > "$L/chaves/$k"; done
  chmod 600 "$L/chaves/"*
  local v
  for v in "$snap" "$base" "$origem"; do
    case "$v" in *$'\n'* | *$'\r'*) falha "valor com quebra de linha não entra no demo.env" ;; esac
  done
  printf '%s=%s\n' SLUG "$slug" SNAP "$snap" BASE_SHA "$base" ORIGEM "$origem" DB "$DB" \
    RAILS_PORT "$rails" VITE_PORT "$vite" REDIS_PORT "$redis" > "$L/demo.env.tmp"
  mv "$L/demo.env.tmp" "$L/demo.env"
  /bin/rm -f "$L/clone-pendente"
  echo "demo $slug registrada: banco $DB, Rails $rails, Vite $vite, Redis $redis"
}

subir_redis() {
  if "$REDISBIN/redis-cli" -p "$REDIS_PORT" ping >/dev/null 2>&1; then
    redis_da_demo || falha "Redis na porta $REDIS_PORT não é desta demo"
    return
  fi
  "$REDISBIN/redis-server" --port "$REDIS_PORT" --bind 127.0.0.1 --save "" --appendonly no \
    --daemonize yes --dir "$L/redis" --logfile "$L/redis.log"
  local n=0
  until "$REDISBIN/redis-cli" -p "$REDIS_PORT" ping >/dev/null 2>&1; do
    n=$((n + 1))
    [ $n -le 20 ] || falha "Redis não subiu na porta $REDIS_PORT (log $L/redis.log)"
    sleep 0.5
  done
}

# Gem que o código da demo pede e o Ruby compartilhado do MacCluster não tem (a branch da 9a traz async-websocket,
# #3530) vai para a pasta da demo ($L/gems, o GEM_HOME do demo_env), nunca para o Ruby compartilhado: o GEM_PATH
# procura primeiro ali e depois nas gems do MacCluster. O Gemfile.lock não muda (BUNDLE_FROZEN). Sem gem faltando, nada
# baixa. A pasta some com a demo no down --apagar.
instalar_gems_que_faltam() {
  if demo_env ruby -S bundle check > "$L/bundle.log" 2>&1; then
    return 0
  fi
  echo "gems que o Ruby do MacCluster não tem: instalando só na pasta da demo ($L/gems)..."
  demo_env ruby -S bundle install --jobs 4 >> "$L/bundle.log" 2>&1 ||
    { /usr/bin/tail -30 "$L/bundle.log"; falha "bundle install falhou (log: $L/bundle.log)"; }
  /usr/bin/tail -1 "$L/bundle.log"
}

preparar() {
  carregar_estado
  [ ! -f "$L/preparado" ] || return 0
  sem_segredo "$SNAP"
  subir_redis
  cd "$SNAP"
  echo "pnpm install (painel)..."
  demo_env pnpm install --frozen-lockfile --prefer-offline > "$L/pnpm.log" 2>&1 ||
    { /usr/bin/tail -30 "$L/pnpm.log"; falha "pnpm install falhou (log: $L/pnpm.log)"; }
  echo "pnpm install (playwright, para os prints)..."
  (cd tests/playwright && demo_env pnpm install --frozen-lockfile --prefer-offline --ignore-scripts) > "$L/pnpm-pw.log" 2>&1 ||
    { /usr/bin/tail -30 "$L/pnpm-pw.log"; falha "pnpm install do playwright falhou (log: $L/pnpm-pw.log)"; }
  instalar_gems_que_faltam
  echo "role $ROLE e banco $DB (dono: $ROLE) + extensões..."
  criar_banco_e_role
  echo "banco $DB: schema:load + seed (como $ROLE)..."
  demo_env ruby bin/rails db:schema:load db:seed > "$L/banco.log" 2>&1 ||
    { /usr/bin/tail -30 "$L/banco.log"; falha "preparo do banco falhou (log: $L/banco.log)"; }
  echo "dados de exemplo da conta + idioma pt-BR..."
  demo_env ruby bin/rails runner "$KIT/preparar_conta.rb" > "$L/conta.log" 2>&1 ||
    { /usr/bin/tail -30 "$L/conta.log"; falha "seed da conta falhou (log: $L/conta.log)"; }
  /usr/bin/tail -1 "$L/conta.log"
  /usr/bin/touch "$L/preparado"
}

# Processos de longa duração: o subir chama estes por nohup, cada um num grupo de processos próprio.
_rails() { carregar_estado; cd "$SNAP"; COM_VARIAVEIS=$VARIAVEIS demo_env ruby bin/rails s -p "$RAILS_PORT" -b 127.0.0.1; }
_vite() { carregar_estado; cd "$SNAP"; demo_env ruby bin/vite dev; }
# Sem `bundle exec sidekiq` pelo mesmo motivo do Rails e do Vite: o lançador da gem pode não estar no bin/ do Ruby
# compartilhado. O Bundler acha o executável dentro da gem.
# Filas critical, high e default (avisos do ActionCable, call.status, passagem, gravação, envio ao motor) e
# scheduled_jobs, mas nela só os crons de CRONS_DA_DEMO (DEMO_CRONS no demo_env, filtro em lib/demo_crons.rb): o
# refresh da capacidade do motor, que a tela lê do cache para ligar a chave das ligações, e a varredura do toque
# perdido (#3502). Os outros 75 crons da agenda não entram, e os das filas low e housekeeping nem são ouvidos: os que
# falam com serviço de fora (câmbio, IMAP, webhooks, resumo pago da IA) não rodam. Job posto em scheduled_jobs por uma
# ação na tela roda. O initializer soma o capsule `agent_tools` (#1430, ferramentas HTTP dos agentes): só chama fora
# se a conta da demo tiver uma ferramenta cadastrada. O `sidekiq_alive` sai (DISABLE_SIDEKIQ_ALIVE no demo_env): ele
# abriria um healthcheck em 0.0.0.0:7433, visível na rede de casa e na mesma porta para toda demo (medido no smoke de
# 09/12/2026, #3557).
_sidekiq() {
  carregar_estado
  cd "$SNAP"
  COM_VARIAVEIS=$VARIAVEIS demo_env ruby -rbundler/setup -e 'load Gem.bin_path("sidekiq", "sidekiq")' -- -C config/sidekiq.yml \
    -q critical -q high -q default -q scheduled_jobs
}
# A ponte de voz (#3530): lê a fila voz:comandos no Redis da demo e liga o áudio do motor à OpenAI Realtime com a chave
# da conta (integração "IA do CRM"), nunca uma chave do ambiente. Mesmo código e mesmas variáveis do Sidekiq.
_voz() { carregar_estado; cd "$SNAP"; COM_VARIAVEIS=$VARIAVEIS demo_env ruby bin/ponte_de_voz; }

# O processo $1 roda nesta demo? Os dois só com o arquivo de variáveis; a ponte, só se o código a tiver.
processo_cabe() {
  [ -f "$VARIAVEIS" ] || return 1
  [ "$1" != voz ] || [ -f "$SNAP/bin/ponte_de_voz" ]
}

# Sobe o servidor num grupo de processos novo (setpgrp + exec): o PID lançado é o PGID, e o descer derruba o
# grupo inteiro (wrapper, Rails/Vite e filhos como esbuild e fsevent_watch) e confere que todos morreram.
# Grava o instante em que o líder nasceu (lstart, que não muda no exec) antes do PGID: o grupo_da_demo só aceita o
# grupo se o líder vivo tiver esse mesmo início e o comando "/bin/bash $KIT/no_m2.sh _<nome> <slug>".
lancar() {
  local nome=$1 log=$2 pid
  nohup /usr/bin/perl -e 'setpgrp(0, 0) or die "setpgrp: $!"; exec @ARGV or die "exec: $!"' \
    /bin/bash "$KIT/no_m2.sh" "_$nome" "$slug" > "$log" 2>&1 < /dev/null &
  pid=$!
  ler_processo "$pid"
  [ -n "$PROC_INICIO" ] || falha "o $nome saiu assim que nasceu (log $log)"
  printf '%s\n' "$PROC_INICIO" > "$L/pids/$nome.inicio"
  echo "$pid" > "$L/pids/$nome.pgid"
}

subir() {
  carregar_estado
  subir_redis
  mkdir -p "$L/pids"
  porta_nossa_ou_livre rails "$RAILS_PORT"
  porta_nossa_ou_livre vite "$VITE_PORT"
  # Porta livre não quer dizer grupo morto: o anterior pode estar subindo ou travado sem escutar. O parar_servico
  # derruba o grupo confirmado e espera; só então sobe outro (senão o antigo ficaria órfão, fora do down).
  if ! escuta "$VITE_PORT"; then
    parar_servico vite "$VITE_PORT" || falha "o Vite anterior não parou; não subi outro por cima"
    lancar vite "$L/vite.log"
  fi
  if ! escuta "$RAILS_PORT"; then
    parar_servico rails "$RAILS_PORT" || falha "o Rails anterior não parou; não subi outro por cima"
    /bin/rm -f "$SNAP/tmp/pids/server.pid"
    lancar rails "$L/rails.log"
  fi
  subir_processos_do_motor
  echo "esperando o login responder em http://127.0.0.1:$RAILS_PORT/app/login (a 1a vez compila, leva minutos)..."
  local inicio=$SECONDS codigo
  while :; do
    codigo=$(/usr/bin/curl -s -o /dev/null -w '%{http_code}' --max-time 10 "http://127.0.0.1:$RAILS_PORT/app/login" || true)
    [ "$codigo" = "200" ] && break
    if [ $((SECONDS - inicio)) -gt "$ESPERA_RAILS_SEGUNDOS" ]; then
      /usr/bin/tail -20 "$L/rails.log"
      falha "Rails não respondeu em ${ESPERA_RAILS_SEGUNDOS}s (último HTTP $codigo; log $L/rails.log)"
    fi
    sleep 5
  done
  # Com o Rails já no ar (reiniciar-vite, ou só o Vite relançado), o login responde antes de o Vite escutar.
  local n=0
  until escuta "$VITE_PORT"; do
    if [ $n -ge "$ESPERA_VITE_SEGUNDOS" ]; then
      /usr/bin/tail -20 "$L/vite.log"
      falha "Vite não subiu em ${ESPERA_VITE_SEGUNDOS}s (log $L/vite.log)"
    fi
    sleep 1
    n=$((n + 1))
  done
  conferir_processos_do_motor
  echo "painel no ar em $((SECONDS - inicio))s"
}

# O Sidekiq e a ponte de voz só rodam na demo com o arquivo de variáveis (demo com o motor WAHA). Sem o arquivo, um que
# tenha ficado de antes é parado: a demo comum continua sem executar job. NOVOS: os que este subir lançou.
subir_processos_do_motor() {
  local nome
  NOVOS=''
  for nome in $PROCESSOS_DO_MOTOR; do
    grupo_da_demo "$nome"
    if ! processo_cabe "$nome"; then
      parar_servico "$nome" || falha "o processo $nome de antes não parou"
      continue
    fi
    [ -z "$GRUPO" ] || continue
    parar_servico "$nome" || falha "o processo $nome anterior não parou; não subi outro por cima"
    lancar "$nome" "$L/$nome.log"
    NOVOS="$NOVOS $nome"
  done
}

# Sidekiq ou ponte que morre no boot (config, Redis, gem) não escuta porta: confere que o grupo segue vivo depois de
# uns segundos. Só os que acabaram de subir; o que já estava no ar não faz esperar.
conferir_processos_do_motor() {
  local nome
  [ -n "$NOVOS" ] || return 0
  sleep "$ESPERA_SIDEKIQ_SEGUNDOS"
  for nome in $NOVOS; do
    grupo_da_demo "$nome"
    [ -n "$GRUPO" ] || { /usr/bin/tail -20 "$L/$nome.log"; falha "o processo $nome não ficou de pé (log $L/$nome.log)"; }
    echo "$nome no ar (log $L/$nome.log)"
  done
}

# Para o Sidekiq e a ponte de voz (os que estiverem de pé). Devolve 1 se algum não parar.
parar_processos_do_motor() {
  local nome ok=true
  for nome in $PROCESSOS_DO_MOTOR; do
    parar_servico "$nome" || ok=false
  done
  $ok
}

# Para um servidor da demo pelo grupo gravado, só se o grupo_da_demo o confirmou (líder com o mesmo início e o
# mesmo comando). Registro que não confere nunca dá OK sozinho: sem mandar sinal, conta os processos vivos do PGID
# gravado; só com zero o registro sai (e a porta decide), senão falha.
# Devolve 1 (sem matar mais nada) se a porta continuar escutando ou sobrar processo do grupo depois de 30 s.
# Sem porta ($2 vazio, o Sidekiq): só o grupo decide.
parar_servico() {
  local nome=$1 porta=${2:-} grupo n=0 vivos
  if [ -n "$porta" ]; then porta_nossa_ou_livre "$nome" "$porta"; else grupo_da_demo "$nome"; fi
  grupo=$GRUPO
  if [ "$GRUPO_SITUACAO" = nao-confere ]; then
    membros_do_grupo "$GRUPO_GRAVADO"
    [ -z "$MEMBROS" ] ||
      falha "pids/$nome.pgid ($GRUPO_GRAVADO) não confere com o processo vivo (início ou comando diferente) e o" \
        "grupo tem processos vivos: ${MEMBROS//$'\n'/ }. Não mandei sinal; confira à mão" \
        "(docs/runbooks/demo-tela-real.md, 'Demo de kit antigo')"
  fi
  MEMBROS=''
  [ -z "$grupo" ] || membros_do_grupo "$grupo"
  [ -z "$MEMBROS" ] || kill -TERM -- "-$grupo" || true
  while :; do
    MEMBROS=''
    [ -z "$grupo" ] || membros_do_grupo "$grupo"
    vivos=$MEMBROS
    ESCUTA=''
    [ -z "$porta" ] || escutando "$porta"
    [ -n "$vivos" ] || [ -n "$ESCUTA" ] || break
    if [ $n -ge 30 ]; then
      echo "$nome: depois de 30 s, porta $porta escutando=[${ESCUTA//$'\n'/ }]" \
        "processos do grupo $grupo vivos=[${vivos//$'\n'/ }]" >&2
      return 1
    fi
    sleep 1
    n=$((n + 1))
  done
  /bin/rm -f "$L/pids/$nome.pgid" "$L/pids/$nome.inicio"
  return 0
}

descer() {
  carregar_estado
  local ok=true
  parar_servico rails "$RAILS_PORT" || ok=false
  parar_servico vite "$VITE_PORT" || ok=false
  parar_processos_do_motor || ok=false
  if escuta "$REDIS_PORT"; then
    redis_da_demo || falha "Redis na porta $REDIS_PORT não é desta demo; não mexi"
    "$REDISBIN/redis-cli" -p "$REDIS_PORT" shutdown nosave >/dev/null 2>&1 || true
    local n=0
    while escuta "$REDIS_PORT" && [ $n -lt 20 ]; do sleep 0.5; n=$((n + 1)); done
    ! escuta "$REDIS_PORT" || { echo "Redis ainda escutando na porta $REDIS_PORT" >&2; ok=false; }
  fi
  $ok || falha "não consegui parar todos os servidores da demo; nada foi apagado"
  echo "servidores da demo $slug desligados"
}

reiniciar_vite() {
  carregar_estado
  parar_servico vite "$VITE_PORT" || falha "o Vite não parou"
  subir
}

# Descarta um snapshot que o up criou mas não chegou a registrar (sem demo.env).
descartar_snapshot() {
  local snapdir=$1
  [ ! -f "$L/demo.env" ] || falha "a demo está registrada; use bin/demo down $slug --apagar"
  snapshot_valido "$snapdir"
  local pendente
  if [ ! -e "$snapdir" ]; then
    # Nada nesta máquina (o clone nem começou): só limpa o registro, se for deste caminho.
    if [ -f "$L/clone-pendente" ]; then
      pendente=$(/bin/cat "$L/clone-pendente") || falha "não li $L/clone-pendente"
      [ "$pendente" != "$snapdir" ] || /bin/rm -f "$L/clone-pendente"
    fi
    return 0
  fi
  [ -f "$L/clone-pendente" ] || falha "sem registro de clone pendente em $L; não apago $snapdir"
  pendente=$(/bin/cat "$L/clone-pendente") || falha "não li $L/clone-pendente"
  [ "$pendente" = "$snapdir" ] || falha "o clone pendente é $pendente, não $snapdir; não apago"
  marcador_confere "$snapdir"
  snapshot_so_meu "$snapdir"
  if em_uso "$snapdir"; then falha "snapshot em uso: $snapdir"; fi
  /bin/rm -rf "$snapdir"
  /bin/rm -f "$L/clone-pendente"
  echo "snapshot não registrado descartado no $ONDE: $snapdir"
}

# O snapshot só sai se o marcador do MacCluster disser que ele é este: snapshot_id igual ao nome do diretório.
marcador_confere() {
  local dir=$1
  [ -f "$dir/.maccluster-workspace.json" ] || falha "$dir não tem o marcador do MacCluster; não apago"
  # plutil (do macOS) lê o JSON: o descarte de um snapshot que não chegou inteiro não pode depender do Ruby dele.
  local id
  id=$(/usr/bin/plutil -extract snapshot_id raw -o - "$dir/.maccluster-workspace.json") ||
    falha "não li o snapshot_id do marcador de $dir; não apago"
  [ "$id" = "${dir##*/}" ] || falha "o marcador de $dir não é deste snapshot (snapshot_id diferente do nome); não apago"
}

reiniciar_rails() {
  carregar_estado
  parar_servico rails "$RAILS_PORT" || falha "o Rails não parou"
  # O Sidekiq e a ponte de voz rodam o mesmo código e as mesmas variáveis: voltam junto.
  parar_processos_do_motor || falha "o Sidekiq ou a ponte de voz não parou"
  subir
}

migrar() {
  carregar_estado
  cd "$SNAP"
  demo_env ruby bin/rails db:migrate > "$L/migrate.log" 2>&1 ||
    { /usr/bin/tail -30 "$L/migrate.log"; falha "db:migrate falhou (log $L/migrate.log)"; }
  echo "db:migrate aplicado no banco $DB"
}

pnpm_de_novo() {
  carregar_estado
  cd "$SNAP"
  demo_env pnpm install --frozen-lockfile --prefer-offline > "$L/pnpm.log" 2>&1 ||
    { /usr/bin/tail -30 "$L/pnpm.log"; falha "pnpm install falhou (log $L/pnpm.log)"; }
  echo "pnpm install refeito"
}

flag() {
  carregar_estado
  cd "$SNAP"
  demo_env DEMO_FLAG="${1:?flag}" DEMO_CONTA="${2:-1}" ruby bin/rails runner "$KIT/ligar_flag.rb" > "$L/flag.log" 2>&1 ||
    { /usr/bin/tail -20 "$L/flag.log"; falha "não liguei a flag (log $L/flag.log)"; }
  /usr/bin/tail -1 "$L/flag.log"
}

semear() {
  carregar_estado
  local arquivo=$L/seeds/${1:?arquivo}
  [ -f "$arquivo" ] || falha "seed não chegou: $arquivo"
  cd "$SNAP"
  demo_env DEMO_PASTA="$L" ruby bin/rails runner "$arquivo" > "$L/seed.log" 2>&1 ||
    { /usr/bin/tail -30 "$L/seed.log"; falha "seed falhou (log $L/seed.log)"; }
  # Só exibição: linha nenhuma depois do filtro não é erro (o erro do seed já parou acima).
  /usr/bin/grep -v 'INFO\|DEBUG' "$L/seed.log" | /usr/bin/tail -15 || :
}

prints() {
  carregar_estado
  local jornadas=$L/prints-entrada/jornadas.json saida=$L/prints-saida
  [ -f "$jornadas" ] || falha "jornadas não chegaram: $jornadas"
  escuta "$RAILS_PORT" || falha "painel desligado. Rode: bin/demo up $slug"
  /bin/rm -rf "$saida"
  mkdir -p "$saida"
  # A senha vai para um arquivo 0600 (umask antes de criar) e o prints.cjs lê de lá: nunca pelo argv nem ambiente.
  local senha
  exigir_ruby
  senha=$("$R/bin/ruby" "$KIT/senha_do_seed.rb" "$SNAP/db/seeds.rb" john@acme.inc) ||
    falha "não li a senha do seed em $SNAP/db/seeds.rb"
  [ -n "$senha" ] || falha "senha do seed vazia em $SNAP/db/seeds.rb"
  (umask 077 && printf '%s\n' "$senha" > "$L/chaves/senha_seed") || falha "não gravei a senha do seed"
  /usr/bin/env -i HOME="$HOME" PATH="$N/bin:/usr/bin:/bin" LANG=en_US.UTF-8 \
    PW="$SNAP/tests/playwright/node_modules/playwright" BASE="http://localhost:$RAILS_PORT" \
    DEMO_SENHA_ARQUIVO="$L/chaves/senha_seed" DEMO_ESTADO_DIR="$L" DEMO_RELATO="$L/relato.json" \
    "$N/bin/node" "$KIT/prints.cjs" "$jornadas" "$saida"
}

# --- variaveis: grava o arquivo de variáveis que chega pela entrada (bin/demo variaveis) ---
# Igualdade exata com um nome da lista (nunca pedaço de texto: "WAHA_API_URL WAHA_API_KEY" não é nome).
permitido() {
  local p
  for p in $PERMITIDAS; do [ "$1" != "$p" ] || return 0; done
  return 1
}

# Confere cada linha antes de gravar: NOME=valor, nome de PERMITIDAS, sem repetir, valor não vazio, sem aspas e
# sem \r. Linha vazia e comentário (#) passam. As mensagens dizem a linha e o nome, nunca o valor.
conferir_variaveis() {
  local linha nome valor n=0
  VISTOS=' '
  while IFS= read -r linha || [ -n "$linha" ]; do
    n=$((n + 1))
    case "$linha" in '' | '#'*) continue ;; esac
    case "$linha" in *=*) ;; *) echo "linha $n sem '=' (formato: NOME=valor)" >&2; return 1 ;; esac
    nome=${linha%%=*}
    valor=${linha#*=}
    permitido "$nome" || { echo "linha $n: nome fora da lista ($PERMITIDAS)" >&2; return 1; }
    case "$VISTOS" in *" $nome "*) echo "linha $n: $nome repetida" >&2; return 1 ;; esac
    [ -n "$valor" ] || { echo "linha $n: $nome sem valor" >&2; return 1; }
    case "$valor" in
      \"* | \'*) echo "linha $n: $nome com aspas; escreva o valor sem aspas" >&2; return 1 ;;
      [[:blank:]]* | *[[:blank:]]) echo "linha $n: $nome com espaço no começo ou no fim do valor" >&2; return 1 ;;
      *$'\r'*) echo "linha $n: $nome com fim de linha do Windows (CRLF); salve o arquivo com LF" >&2; return 1 ;;
    esac
    VISTOS="$VISTOS$nome "
  done < "$1"
  [ "$VISTOS" != ' ' ] || { echo "nenhuma variável no arquivo" >&2; return 1; }
}

gravar_variaveis() {
  carregar_estado
  local novo=$L/variaveis.novo
  (umask 077 && /bin/cat > "$novo") || { /bin/rm -f "$novo"; falha "não gravei o arquivo de variáveis"; }
  /bin/chmod 600 "$novo" || { /bin/rm -f "$novo"; falha "não ajustei a permissão do arquivo de variáveis"; }
  if ! conferir_variaveis "$novo"; then
    /bin/rm -f "$novo"
    falha "arquivo de variáveis recusado; nada mudou na demo"
  fi
  /bin/mv "$novo" "$VARIAVEIS" || falha "não troquei o arquivo de variáveis"
  echo "variáveis gravadas na demo:${VISTOS% }"
  # O Sidekiq e a ponte que estavam de pé leram as variáveis antigas: saem agora, com ou sem o Rails no ar.
  parar_processos_do_motor || falha "o Sidekiq ou a ponte de voz com as variáveis antigas não parou"
  if escuta "$RAILS_PORT"; then
    echo "reiniciando o painel para ler as variáveis e subir o Sidekiq (e a ponte de voz, se o código a tiver)..."
    reiniciar_rails
  else
    echo "o painel lê as variáveis e sobe o Sidekiq (e a ponte de voz, se o código a tiver) no próximo bin/demo up $slug"
  fi
}

# Valores do demo.env, um por linha e sem escape (o bin/demo lê com awk).
# shellcheck disable=SC2153
mostrar_estado() {
  carregar_estado
  printf '%s=%s\n' SLUG "$SLUG" SNAP "$SNAP" BASE_SHA "$BASE_SHA" ORIGEM "$ORIGEM" DB "$DB" \
    RAILS_PORT "$RAILS_PORT" VITE_PORT "$VITE_PORT" REDIS_PORT "$REDIS_PORT"
  if [ -f "$L/apagado-no-m2" ]; then echo "EM_REMOCAO=sim"; else echo "EM_REMOCAO=nao"; fi
  if [ -f "$VARIAVEIS" ]; then echo "VARIAVEIS=sim"; else echo "VARIAVEIS=nao"; fi
}

# Um SQL no banco da demo, como a role da demo (sem superuser, sem CREATEDB): ela não cria nem apaga outro banco
# e não lê banco de que não é dona. Opções do psql não passam (o argumento vai inteiro no -c), o psqlrc não é lido
# (-X) e meta-comando (\c outro_banco, \! comando) é recusado.
psql_cmd() {
  carregar_estado
  local sql=${1:?uso: bin/demo psql <slug> \"SQL\"}
  # Com -c, o psql roda SQL puro OU um único meta-comando, que é sempre o texto começando com "\".
  local inicio=${sql#"${sql%%[![:space:]]*}"}
  case "$inicio" in "\\"*) falha 'meta-comando do psql (começa com \) não é aceito; mande só SQL' ;; esac
  psql_da_role -d "$DB" -c "$sql"
}


# Ordem: (a) confere caminho e marcador; (b) desce os servidores da demo pelo grupo gravado e confere que portas e
# processos pararam (senão falha antes de qualquer dropdb ou rm); (c) em_uso no snapshot, sem exceção nenhuma: se
# algo ainda o segura, recusa com a demo parada (reversível: up de novo). Só então apaga. No fim deixa o marcador
# `apagado-no-m2` (nome de quando a demo só subia no M2; vale em qualquer máquina) e o demo.env: o bin/demo apaga o
# snapshot do Mac de onde foi chamado, se for outro, e só depois chama `fechar`, que apaga a pasta. Se esse passo
# falhar, repetir `bin/demo down <slug> --apagar` termina.
apagar() {
  carregar_estado
  if [ -f "$L/apagado-no-m2" ]; then
    echo "banco e snapshot do $ONDE já apagados antes; falta só terminar"
    return 0
  fi
  case "$DB" in "$PREFIXO_BANCO"*) ;; *) falha "banco fora do kit: $DB" ;; esac
  case "$ROLE" in "$PREFIXO_ROLE"?*) ;; *) falha "role fora do kit: $ROLE" ;; esac
  # Prova positiva da role antes de mexer em qualquer coisa: se existir, tem de ser sem privilégio.
  if role_existe; then
    local super
    super=$(psql_demo -d postgres -Atc "SELECT rolsuper::text || rolcreatedb::text || rolcreaterole::text FROM pg_roles WHERE rolname = '$ROLE'") ||
      falha "não li a role $ROLE"
    [ "$super" = "falsefalsefalse" ] || falha "a role $ROLE tem privilégio (super/createdb/createrole: $super); não é do kit, nada apagado"
  fi
  local snapdir=${SNAP%/src}
  snapshot_valido "$snapdir"
  if [ -d "$snapdir" ]; then
    marcador_confere "$snapdir"
    snapshot_so_meu "$snapdir"
  fi
  descer
  if [ -d "$snapdir" ] && em_uso "$snapdir"; then
    falha "demo parada, nada apagado: algo ainda segura $snapdir. Suba de novo com bin/demo up $slug ou repita o down"
  fi
  if banco_existe "$DB"; then
    "$PGBIN/dropdb" -h "$PG_HOST" -p "$PG_PORT" -U postgres --force "$DB"
    echo "banco $DB apagado"
  fi
  if [ -d "$snapdir" ]; then
    /bin/rm -rf "$snapdir"
    echo "snapshot apagado no $ONDE: $snapdir"
  fi
  if role_existe; then
    psql_demo -d postgres -c "DROP ROLE \"$ROLE\"" > /dev/null || falha "não apaguei a role $ROLE (ainda é dona de algo?)"
    echo "role $ROLE apagada"
  fi
  /usr/bin/touch "$L/apagado-no-m2"
}

fechar() {
  [ -f "$L/apagado-no-m2" ] || falha "fechar só depois do apagar"
  case "$L" in "$RAIZ"/?*) ;; *) falha "pasta suspeita: $L" ;; esac
  /bin/rm -rf "$L"
  echo "pasta da demo apagada no $ONDE: $L"
}

case "$cmd" in
  checar) checar "$@" ;;
  clonar-base) clonar_base "$@" ;;
  iniciar) iniciar "$@" ;;
  preparar) preparar ;;
  subir) subir ;;
  descer) descer ;;
  reiniciar-rails) reiniciar_rails ;;
  reiniciar-vite) reiniciar_vite ;;
  descartar-snapshot) descartar_snapshot "$@" ;;
  fechar) fechar ;;
  migrar) migrar ;;
  pnpm) pnpm_de_novo ;;
  flag) flag "$@" ;;
  semear) semear "$@" ;;
  prints) prints ;;
  psql) psql_cmd "$@" ;;
  apagar) apagar ;;
  estado) mostrar_estado ;;
  variaveis) gravar_variaveis ;;
  parar-processos) carregar_estado; parar_processos_do_motor || falha "o Sidekiq ou a ponte de voz não parou" ;;
  existe) [ -f "$L/demo.env" ] && echo sim || echo nao ;;
  _rails) _rails ;;
  _vite) _vite ;;
  _sidekiq) _sidekiq ;;
  _voz) _voz ;;
  *) falha "comando desconhecido: $cmd" ;;
esac
