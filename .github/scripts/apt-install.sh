#!/usr/bin/env bash
# Instala pacotes do apt no runner sem deixar a rede derrubar o job.
#   #1131: cada tentativa tem teto de tempo; se travar ou falhar, conserta o dpkg e tenta de novo.
#   #3045: baixa do espelho oficial do Ubuntu, nao do regional da Azure/AWS.
#   #3756: os nos do RSpec instalam os .deb do cache do Actions, sem rede. O apt pela rede caia por motivos
#          fora do nosso controle (espelho sem indice, repositorio da Microsoft com 403) e tirava PR da fila.
#
# Uso:
#   apt-install.sh [opcoes do apt] pacote ...                  instala pela rede
#   apt-install.sh --do-cache DIR [opcoes do apt] pacote ...   instala os .deb de DIR sem rede; se nao der, pela rede
#   apt-install.sh --baixar-para DIR [opcoes do apt] pacote ...  so baixa os .deb para DIR (aquece o cache)
set -uo pipefail

ATTEMPTS=3
ATTEMPT_TIMEOUT=240
ESPERA=${APT_ESPERA:-20}
APT_OPTS=(-o Acquire::Retries=3 -o Acquire::http::Timeout=30 -o Acquire::https::Timeout=30 -o DPkg::Lock::Timeout=60)

modo=rede
dir=
case "${1:-}" in
  --do-cache|--baixar-para)
    modo=$1
    dir=${2:?falta a pasta dos .deb}
    shift 2
    ;;
esac

pacotes=()
for arg in "$@"; do
  case $arg in
    -*) ;;
    *) pacotes+=("$arg") ;;
  esac
done

# Confere, sem rede, que o apt ja nao tem nada a instalar para os pacotes pedidos. Pergunta ao apt e nao ao dpkg:
# no Ubuntu 24.04, libvips42 e nome virtual (o pacote e libvips42t64) e o dpkg-query diria que nao esta instalado.
pedidos_instalados() {
  timeout -k 10 "$ATTEMPT_TIMEOUT" sudo DEBIAN_FRONTEND=noninteractive apt-get "${APT_OPTS[@]}" install --no-download -y "$@"
}

# O apt-get update sai com erro quando um repositorio de terceiro falha (packages.microsoft.com com 403) e com
# sucesso quando o espelho do Ubuntu nao entregou o indice. O que decide e o indice conhecer os pacotes pedidos.
no_indice() {
  local p
  for p in "${pacotes[@]}"; do
    apt-cache show "$p" >/dev/null 2>&1 || { echo "::warning::o índice do apt não tem $p"; return 1; }
  done
}

# O que a imagem ja traz em versao igual ou mais nova fica como esta; o resto vem dos .deb. O apt-get ordena a
# instalacao (Pre-Depends, gatilhos) e, com --no-download, nao toca a rede: se faltar algo, falha e cai no apt.
# Dir::Cache::archives aponta para a pasta do cache: quando a lista do runner tem a mesma versao do .deb, o apt
# pode escolher a fonte remota em vez do arquivo local e recusar ("Unable to fetch some archives"); com ele, acha o
# arquivo pelo nome e pelo tamanho. Se o apt ainda recusar, o dpkg instala os mesmos arquivos, tambem sem rede.
instalar_do_cache() {
  local deb nome versao atual debs=()
  for deb in "$dir"/*.deb; do
    [ -e "$deb" ] || { echo "Sem cache dos .deb para esta imagem: instalando pela rede."; return 1; }
    nome=$(dpkg-deb -f "$deb" Package) && versao=$(dpkg-deb -f "$deb" Version) || return 1
    atual=$(dpkg-query -W -f='${db:Status-Status} ${Version}' "$nome" 2>/dev/null)
    if [ "${atual%% *}" = installed ] && dpkg --compare-versions "${atual#* }" ge "$versao"; then
      continue
    fi
    debs+=("$deb")
  done
  echo "Instalando ${#debs[@]} pacotes do cache, sem rede."
  [ "${#debs[@]}" -gt 0 ] || { pedidos_instalados "$@"; return; }
  mkdir -p "$dir/partial"
  if timeout -k 10 "$ATTEMPT_TIMEOUT" sudo DEBIAN_FRONTEND=noninteractive apt-get "${APT_OPTS[@]}" \
       -o "Dir::Cache::archives=$dir" install --no-download -y "${debs[@]}" && pedidos_instalados "$@"; then
    echo "Conversores instalados do cache pelo apt-get, sem rede."
    return 0
  fi
  echo "::warning::o apt-get não instalou do cache; tentando o dpkg com os mesmos arquivos"
  if timeout -k 10 "$ATTEMPT_TIMEOUT" sudo DEBIAN_FRONTEND=noninteractive dpkg -i "${debs[@]}" && pedidos_instalados "$@"; then
    echo "Conversores instalados do cache pelo dpkg, sem rede."
    return 0
  fi
  echo "::warning::o cache dos .deb não instalou tudo; instalando pela rede"
  return 1
}

if [ "$modo" = --do-cache ]; then
  instalar_do_cache "$@" && exit 0
fi

# Os espelhos regionais da Azure/AWS podem esgotar as tentativas antes de baixar os conversores (#3045).
# Usa o oficial por HTTPS, mantendo caminhos, ordem e prioridades do arquivo do runner.
MIRRORS=${APT_MIRRORS:-/etc/apt/apt-mirrors.txt}
if [ -f "$MIRRORS" ]; then
  sudo sed -i -E 's#https?://(azure|[a-z0-9-]+\.ec2)\.archive\.ubuntu\.com/#https://archive.ubuntu.com/#g' "$MIRRORS"
  cat "$MIRRORS"
fi

if [ "$modo" = --baixar-para ]; then
  sudo mkdir -p "$dir/partial"
  acao=(install --download-only -o "Dir::Cache::archives=$dir")
else
  # --fix-broken: termina o que o dpkg do cache deixou pela metade.
  acao=(install --fix-broken)
fi

for attempt in $(seq 1 "$ATTEMPTS"); do
  timeout -k 10 "$ATTEMPT_TIMEOUT" sudo apt-get "${APT_OPTS[@]}" update -q ||
    echo "::warning::apt-get update saiu com erro; segue se o índice tiver os pacotes"
  if no_indice &&
     timeout -k 10 "$ATTEMPT_TIMEOUT" sudo DEBIAN_FRONTEND=noninteractive apt-get "${APT_OPTS[@]}" "${acao[@]}" -y "$@"; then
    if [ "$modo" != --baixar-para ]; then
      exit 0
    fi
    sudo rm -rf "$dir/partial" "$dir/lock"
    sudo chown -R "$(id -u):$(id -g)" "$dir"
    compgen -G "$dir/*.deb" >/dev/null && exit 0
    echo "::error::o apt não baixou nenhum .deb para $dir"
    exit 1
  fi
  echo "::warning::apt falhou ou passou de ${ATTEMPT_TIMEOUT}s (tentativa ${attempt}/${ATTEMPTS})"
  sudo dpkg --configure -a || true
  [ "$attempt" -lt "$ATTEMPTS" ] && sleep $((attempt * ESPERA))
done

echo "::error::apt não instalou: $*"
exit 1
