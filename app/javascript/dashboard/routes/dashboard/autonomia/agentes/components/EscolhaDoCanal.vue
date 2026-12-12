<script setup>
import { nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import EscolhaRadio from './EscolhaRadio.vue';

// #1720 — a lista de canais de "Onde atende" (cartões-rádio), com o aviso de troca e o de leitura
// parcial. Fica solta na criação e, na gaveta da página, embaixo de "Sim, no canal:" (`recuada`).
// `troca`: o resultado do trocaNoCanal para a caixa escolhida, ou null.
// #3785 — `escondidos`: quantas caixas ficaram em "Ver outros canais" (o toque emite `verTodos` e o foco vai para a
// lista). `saidas`: [{ valor, canal, href }], o link das configurações logo abaixo da caixa com robô de outro sistema.
const props = defineProps({
  rotulo: { type: String, required: true },
  opcoes: { type: Array, required: true },
  modelValue: { type: Number, default: null },
  nome: { type: String, required: true },
  troca: { type: Object, default: null },
  todosOcupados: { type: Boolean, default: false },
  semLeitura: { type: Boolean, default: false },
  recuada: { type: Boolean, default: false },
  escondidos: { type: Number, default: 0 },
  saidas: { type: Array, default: () => [] },
});

const emit = defineEmits(['update:modelValue', 'verTodos']);
const lista = ref(null);
// O foco vai para a primeira caixa que apareceu (a marcada pode estar no meio da lista inteira).
const mostrarTodos = async () => {
  const antes = new Set(props.opcoes.map(opcao => opcao.valor));
  emit('verTodos');
  await nextTick();
  const indice = props.opcoes.findIndex(opcao => !antes.has(opcao.valor));
  lista.value?.querySelectorAll('[role="radio"]')[indice]?.focus();
};
const { t } = useI18n();
const NS = 'AGENTS.JORNADA.ONDE_QUANDO';
</script>

<template>
  <div
    data-canais-primeiro
    class="flex flex-col gap-2"
    :class="recuada ? 'ps-4 ms-2.5 border-s-2 border-n-slate-6' : ''"
  >
    <p v-if="todosOcupados" class="m-0 text-sm text-n-slate-11">
      {{ t(`${NS}.TODOS_OCUPADOS`, { nome }) }}
    </p>
    <div ref="lista">
      <EscolhaRadio
        :rotulo="rotulo"
        :opcoes="opcoes"
        :model-value="modelValue"
        @update:model-value="emit('update:modelValue', $event)"
      >
        <template
          v-for="saida in saidas"
          :key="saida.valor"
          #[`depois-${saida.valor}`]
        >
          <a
            data-saida-externa
            :href="saida.href"
            target="_blank"
            rel="noopener noreferrer"
            class="relative inline-flex items-center gap-1 -mt-2 mb-2 text-sm font-medium underline ms-12 min-h-11 w-fit text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          >
            {{ t(`${NS}.EXTERNO_ABRIR`, { canal: saida.canal }) }}
            <span class="i-lucide-external-link size-4" aria-hidden="true" />
            <span class="sr-only">{{
              t('AGENTS.JORNADA.COMUM.NOVA_ABA')
            }}</span>
          </a>
        </template>
      </EscolhaRadio>
    </div>
    <button
      v-if="escondidos > 0"
      data-ver-todos
      type="button"
      class="inline-flex items-center gap-1 text-sm font-medium rounded-lg w-fit min-h-11 text-n-blue-11 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
      @click="mostrarTodos"
    >
      <span class="i-lucide-chevron-down size-4" aria-hidden="true" />
      {{ t(`${NS}.VER_TODOS`, { n: escondidos }, escondidos) }}
    </button>
    <p
      v-if="troca"
      data-troca
      class="flex items-start gap-2 p-3 m-0 text-sm rounded-xl bg-n-amber-2 ring-1 ring-inset ring-n-amber-6 text-n-slate-12"
    >
      <span
        class="i-lucide-triangle-alert size-5 shrink-0 text-n-amber-11"
        aria-hidden="true"
      />
      <span class="flex flex-col gap-1">
        <span>
          {{ t(`${NS}.TROCA`, { outro: troca.nome, canal: troca.canal }) }}
        </span>
        <!-- #1366: era a última caixa dele, então ele para de atender. -->
        <strong
          v-if="troca.atendia && troca.ultimaCaixa"
          data-troca-para
          class="font-semibold"
        >
          {{ t(`${NS}.TROCA_PARA`, { outro: troca.nome }) }}
        </strong>
      </span>
    </p>
    <p v-if="semLeitura" class="m-0 text-sm text-n-slate-11">
      {{ t(`${NS}.SEM_LEITURA`) }}
    </p>
  </div>
</template>
