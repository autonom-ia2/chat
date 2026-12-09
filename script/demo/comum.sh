# shellcheck shell=bash
# Funções do kit de demo (#2140) usadas nos dois lados: o bin/demo (M4) e o no_m2.sh (M2) carregam este arquivo.
# Quem carrega precisa ter definido `falha`.

# em_uso <diretório>
# Devolve 1 ("livre") só depois de LEITURAS_LIVRE leituras vazias SEGUIDAS do lsof; qualquer leitura com PID zera a
# contagem. Passando de TETO_LEITURAS leituras sem chegar lá, é "em uso" (devolve 0 e imprime os PIDs da última
# leitura com PID). Indexador (Spotlight) e buscas de disco abrem arquivo de passagem: por isso a tolerância a
# leitura com PID, e por isso "livre" exige uma sequência limpa, não uma leitura vazia isolada.
# O lsof roda sem -w (nenhum aviso escondido): qualquer linha no stderr conta como "em uso" na hora. Código acima de
# 1 ou falha do mktemp chama `falha`, que encerra o script. O lsof 4.91 do macOS sai com 1 tanto sem nada aberto
# quanto achando processos, então quem decide é saída vazia com stderr vazio. Medição dos avisos com os mounts de
# cada Mac e passo manual: docs/runbooks/demo-tela-real.md, "Checagem de uso".
# Quem chama costuma estar num `if`, onde o set -e não vale, por isso cada passo é conferido à mão.
# Sem exceção de PID: os servidores da demo já foram parados e conferidos antes.
# Tempo medido do lsof +D: ~3 s num snapshot com node_modules (89 mil arquivos) no M2, ~2 s no M4.
# Leitura em que TODO PID é do indexador do Spotlight (Metadata.framework: mdworker_shared, mdworker, mds,
# mds_stores, mdbulkimport) não gasta o TETO_LEITURAS: tem teto próprio, TETO_LEITURAS_INDEXADOR. O Spotlight indexa
# /Users/Shared/maccluster-workspaces apesar do .metadata_never_index (o macOS atual ignora o arquivo; o mdfind acha
# os snapshots), e num snapshot recém-criado ele leva minutos: em 09/12/2026 o descarte automático do up recusou
# apagar por isso (#3557). O indexador continua contando como "em uso" (nenhum PID vira exceção); o kit só espera
# mais por ele: 90 leituras de ~1 s de pausa + ~2–3 s de lsof, uns 5 a 6 min. Excluir a pasta da indexação é do
# MacCluster (nome .noindex na raiz), não do kit.
LEITURAS_LIVRE=5
TETO_LEITURAS=20
TETO_LEITURAS_INDEXADOR=90
INDEXADOR=/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/Metadata.framework/Versions/A/Support
# so_indexador "<pids>": todos os PIDs são do Spotlight? PID que já saiu ou ps que falha: não é (conta no teto normal).
so_indexador() {
  local pid comando
  [ -n "$1" ] || return 1
  for pid in $1; do
    comando=$(/bin/ps -p "$pid" -o comm=) || return 1
    case "$comando" in
      "$INDEXADOR"/mdworker_shared | "$INDEXADOR"/mdworker | "$INDEXADOR"/mds | "$INDEXADOR"/mds_stores | \
        "$INDEXADOR"/mdbulkimport) ;;
      *) return 1 ;;
    esac
  done
  return 0
}
em_uso() {
  local dir=$1 leitura=0 do_indexador=0 seguidas=0 saida ultima='' erro codigo pid
  erro=$(/usr/bin/mktemp "${TMPDIR:-/tmp}/demo-lsof.XXXXXX") || falha "mktemp falhou; não sei se $dir está em uso, não apago"
  [ -n "$erro" ] && [ -f "$erro" ] || falha "mktemp não criou o arquivo; não sei se $dir está em uso, não apago"
  while [ "$leitura" -lt "$TETO_LEITURAS" ] && [ "$do_indexador" -lt "$TETO_LEITURAS_INDEXADOR" ]; do
    leitura=$((leitura + 1))
    codigo=0
    saida=$(/usr/sbin/lsof -t +D "$dir" 2> "$erro") || codigo=$?
    if [ "$codigo" -gt 1 ]; then
      /usr/bin/head -5 "$erro" >&2
      /bin/rm -f "$erro"
      falha "lsof falhou em $dir (saída $codigo); não sei se está em uso, não apago"
    fi
    if [ -s "$erro" ]; then
      echo "lsof avisou em $dir; conta como em uso:" >&2
      /usr/bin/head -5 "$erro" >&2
      /bin/rm -f "$erro"
      return 0
    fi
    if [ -z "$saida" ]; then
      seguidas=$((seguidas + 1))
      if [ "$seguidas" -ge "$LEITURAS_LIVRE" ]; then
        /bin/rm -f "$erro"
        return 1
      fi
    else
      seguidas=0
      ultima=$saida
      if so_indexador "$saida"; then
        # Só o Spotlight: esta leitura sai do teto normal e entra no do indexador.
        leitura=$((leitura - 1))
        do_indexador=$((do_indexador + 1))
        [ "$do_indexador" -ne 1 ] ||
          echo "o Spotlight está lendo $dir; espero ele soltar (até $TETO_LEITURAS_INDEXADOR leituras, uns 5 a 6 min)" >&2
      fi
    fi
    sleep 1
  done
  /bin/rm -f "$erro"
  echo "$dir em uso: sem $LEITURAS_LIVRE leituras vazias seguidas ($leitura com outro processo, $do_indexador só com o Spotlight); última leitura com PID:" >&2
  for pid in $ultima; do /bin/ps -p "$pid" -o pid=,comm= >&2 || echo "$pid (já saiu)" >&2; done
  return 0
}

# ruby_valido <versão>: só "X.Y.Z" com dígitos (vira caminho de pasta: ruby-X.Y.Z).
ruby_valido() {
  case "$1" in
    [0-9]*.[0-9]*.[0-9]*) ;;
    *) falha "versão do Ruby inesperada: '$1' (esperava X.Y.Z)" ;;
  esac
  case "$1" in *[!0-9.]* | *..* | .* | *.) falha "versão do Ruby inesperada: '$1' (esperava X.Y.Z)" ;; esac
}

# snapshot_valido <diretório>: aceita só "$PREFIXO_SNAPSHOT<id>" (quem carrega define PREFIXO_SNAPSHOT), com id não
# vazio, sem "/" e sem começar por "." (o que recusa "." e ".." e qualquer nome oculto). Falha em qualquer outro caso.
snapshot_valido() {
  local id=${1#"$PREFIXO_SNAPSHOT"}
  [ "$id" != "$1" ] || falha "snapshot fora de $PREFIXO_SNAPSHOT: $1"
  case "$id" in
    '' | */* | .*) falha "caminho de snapshot suspeito: $1" ;;
  esac
}

# snapshot_so_meu <diretório>: o lsof sem root só enxerga processos do próprio uid. Por isso o snapshot só sai se
# for deste usuário e tiver modo 700: assim nenhum outro uid comum abre arquivo lá dentro. Root (que o lsof sem
# sudo não vê) fica de fora: documentado no runbook, "Checagem de uso".
snapshot_so_meu() {
  local eu info
  eu=$(/usr/bin/id -u) || falha "id falhou; não sei quem sou"
  info=$(/usr/bin/stat -f '%u %Lp' "$1") || falha "stat falhou em $1; não apago"
  [ "$info" = "$eu 700" ] || falha "$1 não é só deste usuário (dono e modo: $info; esperado $eu 700); não apago"
}
