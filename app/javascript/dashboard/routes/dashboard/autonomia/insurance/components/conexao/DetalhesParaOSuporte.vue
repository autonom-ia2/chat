<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { layerRows } from '../../insuranceContract';
import { useConexaoDaCotacao } from './useConexaoDaCotacao';
import { quando } from './quando';

// #3703 PR 5 — "Detalhes para o suporte": as camadas da conexão e os códigos que o suporte pede, fechados por padrão
// (decisão 7). Quem cuida da corretora não precisa ler nada disto; abre só quando o suporte pede.
const { t } = useI18n();
const route = useRoute();
const NS = 'INSURANCE.CONEXAO_NOVA.FALHA.DETALHES';
const { conexao, produtos } = useConexaoDaCotacao();

const linhas = computed(() => {
  const c = conexao.value;
  const camadas = layerRows(c.layers).map(({ key, state }) => {
    let valor = t(`${NS}.VALOR.${state.toUpperCase()}`);
    const aceito = quando(t, c.last_authenticated_at);
    if (key === 'platform_auth' && state === 'ok' && aceito) {
      valor = `${valor}, ${t(`${NS}.ACEITO`, { quando: aceito })}`;
    }
    return { chave: key, rotulo: t(`${NS}.${key.toUpperCase()}`), valor };
  });
  const lidos = quando(t, c.last_capability_scan_at);
  if (lidos) {
    camadas.push({
      chave: 'produtos',
      rotulo: t(`${NS}.PRODUTOS`),
      valor: t(`${NS}.PRODUTOS_VALOR`, {
        n: produtos.value.length,
        quando: lidos,
      }),
    });
  }
  return camadas;
});

const codigos = computed(() => {
  const c = conexao.value;
  const lista = [];
  if (c.failure?.cause) {
    lista.push(t(`${NS}.PROBLEMA`, { codigo: c.failure.cause }));
  }
  const fora = quando(t, c.fora_desde);
  if (fora) lista.push(t(`${NS}.FORA`, { quando: fora }));
  lista.push(t(`${NS}.CONEXAO`, { conta: route.params.accountId }));
  return lista;
});
</script>

<template>
  <details
    data-detalhes-para-o-suporte
    class="group rounded-2xl bg-n-solid-1 shadow-sm text-n-slate-12"
  >
    <summary
      class="flex items-center gap-3 px-5 cursor-pointer select-none list-none min-h-11 py-3 rounded-2xl focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand [&::-webkit-details-marker]:hidden"
    >
      <span
        aria-hidden="true"
        class="i-lucide-chevron-right size-4 shrink-0 text-n-slate-11 transition-transform group-open:rotate-90 rtl:rotate-180 rtl:group-open:rotate-90"
      />
      <span class="flex flex-col min-w-0">
        <span class="text-sm font-medium">{{ t(`${NS}.TITULO`) }}</span>
        <span class="text-xs text-n-slate-11">{{ t(`${NS}.APOIO`) }}</span>
      </span>
    </summary>
    <div class="flex flex-col gap-3 px-5 pb-5">
      <dl class="grid gap-x-6 gap-y-2 m-0 text-sm sm:grid-cols-[1fr_auto]">
        <template v-for="linha in linhas" :key="linha.chave">
          <dt class="text-n-slate-11" :data-camada="linha.chave">
            {{ linha.rotulo }}
          </dt>
          <dd class="m-0 font-medium sm:text-end">{{ linha.valor }}</dd>
        </template>
      </dl>
      <ul
        data-codigos-do-suporte
        class="flex flex-col gap-1 p-3 m-0 font-mono text-xs list-none rounded-xl bg-n-alpha-1 text-n-slate-11"
      >
        <li v-for="codigo in codigos" :key="codigo" class="break-all">
          {{ codigo }}
        </li>
      </ul>
    </div>
  </details>
</template>
