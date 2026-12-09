#!/bin/bash
# #1431 — uma rodada da régua: grava a chave da OpenAI só no banco local de teste, ingere cada base, roda o placar
# (busca e, com RESPOSTA=1, resposta e juiz) e apaga a chave no fim, mesmo se a rodada cair.
#   grep -m1 '^OPENAI_API_KEY=' <segredos> | cut -d= -f2- |
#     TETO_USD=1 RESPOSTA=1 SAIDA=/fora/do/repo script/rag_placar/rodar.sh <tipo>:<arquivo>[,<arquivo>...]:<perguntas.yml> ...
#   No M4 (sem o arquivo de segredos), do M2: o mesmo pipe para `maccluster exec --node m4 -- bash -c 'cd <src> && ...'`.
# Vários arquivos separados por vírgula viram materiais do mesmo agente (as fotos).
# IA paga: só com teto aprovado. A chave chega só pela entrada padrão, sem ser impressa; nada de chave no repo nem no log.
# As rodadas são sempre uma de cada vez: duas em paralelo disputam a mesma chave no mesmo banco.
set -euo pipefail
cd "$(dirname "$0")/../.."
: "${TETO_USD:?defina TETO_USD (teto aprovado da rodada)}"
: "${SAIDA:?defina SAIDA, fora de qualquer repositório}"
AMBIENTE=script/rag_placar/ambiente.sh

# O VACUUM FULL reescreve a tabela: a linha apagada não fica no arquivo dela no disco do banco de teste. O WAL do
# Postgres de teste guarda a escrita até ser reciclado, na pasta do serviço, só do dono: a chave sai de vez do disco
# com o dropdb do banco de teste no fim da medida (README).
apagar_chave() {
  "$AMBIENTE" runner "InstallationConfig.where(name: 'CAPTAIN_OPEN_AI_API_KEY').delete_all; ActiveRecord::Base.connection.execute('VACUUM FULL installation_configs')" </dev/null >/dev/null 2>&1 || true
}
trap apagar_chave EXIT
# Uma rodada morta à força (kill -9) não passa pelo trap: a chave dela sai aqui, antes da nova.
apagar_chave

GRAVAR='c = InstallationConfig.find_or_initialize_by(name: %q(CAPTAIN_OPEN_AI_API_KEY)); c.value = CHAVE; c.save!; puts %q(chave gravada)'
# #3536 (decisão do Rodrigo de 09/12): a chave chega só pela entrada padrão, no nó que tem o arquivo de segredos e no
# que não tem (o M4, por pipe ao `maccluster exec`). Ela vai direto do stdin para o processo Ruby: não passa por
# variável de shell, ambiente, argv, arquivo nem log, e os comandos seguintes não leem o stdin (já consumido).
"$AMBIENTE" runner "CHAVE = \$stdin.read.strip; abort(%q(chave vazia no stdin)) if CHAVE.empty?; $GRAVAR"

for base in "$@"; do
  # tipo até o primeiro ":", perguntas depois do último: o arquivo pode ser um endereço (http://127.0.0.1:porta/...).
  tipo=${base%%:*}
  resto=${base#*:}
  perguntas=${resto##*:}
  arquivos=${resto%:*}
  IFS=, read -r -a lista <<<"$arquivos"
  # Base do sistema (linha de base de 09/12): `guia:<guia-produto.md>:<perguntas>` e `contratado/<modelo>::<perguntas>`
  # semeiam pelo caminho real de produção (semear_base_do_sistema.rb) e medem com o corte do prompt e com e sem a busca
  # híbrida (medir_base_do_sistema.rb).
  if [ "$tipo" = guia ] || [ "${tipo#contratado/}" != "$tipo" ]; then
    agente=$("$AMBIENTE" runner script/rag_placar/semear_base_do_sistema.rb "$tipo" ${lista[@]+"${lista[@]}"} | tail -1 | ruby -rjson -e 'puts JSON.parse($stdin.read)["agente"]')
    echo "== $tipo agente=$agente"
    AGENTE=$agente PERGUNTAS=$perguntas SAIDA="$SAIDA/${tipo//\//-}" "$AMBIENTE" runner script/rag_placar/medir_base_do_sistema.rb
    continue
  fi
  # Medida por formato (09/12): `link+pdf-certo:...` dá um rótulo à base (o mesmo tipo com vários arquivos ou endereços);
  # o material é ingerido como `link`.
  rotulo=${tipo//+/-}
  tipo=${tipo%%+*}
  ingestao=$("$AMBIENTE" runner script/rag_placar/ingerir.rb "$tipo" "${lista[@]}" | tail -1)
  agente=$(ruby -rjson -e 'puts JSON.parse(ARGV[0])["agente"]' "$ingestao")
  echo "== $rotulo (${#lista[@]} arquivo(s)) $ingestao"
  # MEDIR_COMO_SISTEMA=1: mede pelo medir_base_do_sistema.rb (continuação com `antes:`, reescrita da busca e o corte do
  # prompt, como no atendimento), só com a busca híbrida, e repete a resposta RODADAS vezes (o juiz oscila, #3583).
  if [ "${MEDIR_COMO_SISTEMA:-}" = 1 ]; then
    for rodada in $(seq 1 "${RODADAS:-1}"); do
      AGENTE=$agente PERGUNTAS=$perguntas VARIANTES=hibrida SAIDA="$SAIDA/$rotulo/r$rodada" \
        "$AMBIENTE" runner script/rag_placar/medir_base_do_sistema.rb
    done
    continue
  fi
  AGENTES=$agente PERGUNTAS=$perguntas SAIDA="$SAIDA/$rotulo" "$AMBIENTE" rake autonomia:rag:placar
done
