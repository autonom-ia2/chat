<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import {
  tituloDaLegenda,
  useAgenteDoPost,
} from '../../composables/useAgentesDoPost';

// #3306 — um post ou anúncio de que o agente cuida, na página dele: a foto e o começo da legenda, lidos na Meta pela mesma
// fila dos cartões da lista. Sem leitura, diz o que houve no lugar do título; o clique abre o post mesmo assim.
const props = defineProps({
  // { id, kind: 'post' | 'ad' }
  cuidado: { type: Object, required: true },
});
const emit = defineEmits(['abrir']);

const { t } = useI18n();
const KEY = 'AGENTS.AGENTE_DO_POST';
const ERRO = { acesso: 'SEM_ACESSO', sumiu: 'SUMIU', rede: 'ERRO' };
const { detalhe, erro } = useAgenteDoPost(() => props.cuidado.id, {
  emFila: true,
});
const titulo = computed(() => {
  if (erro.value) return t(`${KEY}.CARTAO.${ERRO[erro.value]}`);
  if (!detalhe.value) return t(`${KEY}.CARTAO.LENDO`);
  return (
    tituloDaLegenda(detalhe.value.legenda).titulo ||
    t(`${KEY}.CARTAO.SEM_LEGENDA`)
  );
});
</script>

<template>
  <li>
    <button
      type="button"
      :data-post="cuidado.id"
      class="flex items-center w-full gap-3 p-3 border-0 text-start rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak hover:bg-n-alpha-1 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
      @click="emit('abrir', cuidado)"
    >
      <img
        v-if="detalhe?.capa"
        :src="detalhe.capa"
        alt=""
        class="object-cover size-12 rounded-xl shrink-0"
      />
      <span
        v-else
        class="size-12 rounded-xl shrink-0 bg-n-alpha-2"
        aria-hidden="true"
      />
      <span class="flex flex-col min-w-0 grow">
        <span class="text-base font-semibold break-words text-n-slate-12">
          {{ titulo }}
        </span>
        <span class="text-sm text-n-slate-11">
          {{ t(`${KEY}.TIPO.${cuidado.kind.toUpperCase()}`) }}
          <template v-if="detalhe?.status === 'paused'">
            {{ `· ${t(`${KEY}.ESTADO.PAUSADO`)}` }}
          </template>
        </span>
      </span>
      <span
        class="i-lucide-chevron-right size-5 shrink-0 text-n-slate-10 rtl:rotate-180"
        aria-hidden="true"
      />
    </button>
  </li>
</template>
