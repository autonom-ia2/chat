<script setup>
// #3669 — uma linha do cartão "Ajustar": o nome e o resumo do que está valendo; o toque abre o detalhe logo abaixo.
// Fechada, o detalhe continua montado (v-show): o que estava sendo mexido não se perde. `presa` é quando algo pede a
// atenção da pessoa (não carregou, não salvou, lista mudada sem salvar): aí a linha fica aberta.
import { computed, ref, useId } from 'vue';

const props = defineProps({
  titulo: { type: String, required: true },
  resumo: { type: String, default: '' },
  abertaDeInicio: { type: Boolean, default: false },
  presa: { type: Boolean, default: false },
  // O resumo pede atenção (ninguém marcado): em âmbar.
  alerta: { type: Boolean, default: false },
  // O resumo só com a linha fechada: aberta, o detalhe já diz o mesmo ("Ligado" duas vezes, no Quem atende).
  resumoSoFechada: { type: Boolean, default: false },
});

const aberta = ref(props.abertaDeInicio);
const mostra = computed(() => aberta.value || props.presa);
const id = useId();
const alternar = () => {
  aberta.value = !mostra.value;
};
</script>

<template>
  <div class="flex flex-col">
    <button
      type="button"
      data-abrir-linha
      :aria-expanded="mostra"
      :aria-disabled="presa || undefined"
      :aria-controls="`${id}-detalhe`"
      class="flex items-center w-full gap-4 py-3 text-start rounded-xl min-h-16 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11 -mx-2 px-2"
      :class="
        presa ? 'cursor-default' : '[@media(hover:hover)]:hover:bg-n-alpha-1'
      "
      @click="alternar"
    >
      <span class="flex flex-col flex-1 min-w-0 gap-0.5">
        <span class="text-base font-semibold text-n-slate-12">
          {{ titulo }}
        </span>
        <span
          v-if="resumo && !(resumoSoFechada && mostra)"
          data-resumo
          class="text-sm break-words"
          :class="alerta ? 'font-medium text-n-amber-11' : 'text-n-slate-11'"
        >
          {{ resumo }}
        </span>
      </span>
      <!-- Presa aberta (algo pede atenção): a seta não faz nada, então não aparece. -->
      <span
        v-if="!presa"
        class="i-lucide-chevron-down size-5 shrink-0 text-n-slate-11 transition-transform motion-reduce:transition-none"
        :class="mostra ? 'rotate-180' : ''"
        aria-hidden="true"
      />
    </button>
    <div
      v-show="mostra"
      :id="`${id}-detalhe`"
      data-detalhe
      class="flex flex-col gap-5 pt-2 pb-5"
    >
      <slot />
    </div>
  </div>
</template>
