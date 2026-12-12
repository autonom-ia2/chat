<script setup>
// #3669 — uma linha com chave de liga e desliga: a linha inteira é o alvo do toque (no mínimo 44 px), e o leitor de tela
// ouve o nome, a frase de apoio e se está ligada. Quem só pode ver lê, no lugar da chave, o estado em palavras.
import { useId } from 'vue';

defineProps({
  titulo: { type: String, required: true },
  apoio: { type: String, default: '' },
  travada: { type: Boolean, default: false },
});

const ligada = defineModel({ type: Boolean, default: false });
const id = useId();

const alternar = travada => {
  if (travada) return;
  ligada.value = !ligada.value;
};
</script>

<template>
  <button
    type="button"
    role="switch"
    :aria-checked="ligada"
    :aria-disabled="travada || undefined"
    :aria-labelledby="`${id}-titulo`"
    :aria-describedby="apoio ? `${id}-apoio` : undefined"
    class="flex items-center w-full gap-4 px-0 py-3 text-start rounded-xl min-h-14 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
    :class="travada ? 'cursor-default' : 'cursor-pointer'"
    data-linha-com-chave
    @click="alternar(travada)"
  >
    <span class="flex flex-col flex-1 min-w-0 gap-0.5">
      <span
        :id="`${id}-titulo`"
        class="text-base font-semibold text-n-slate-12"
        data-linha-titulo
      >
        {{ titulo }}
      </span>
      <span v-if="apoio" :id="`${id}-apoio`" class="text-sm text-n-slate-11">
        {{ apoio }}
      </span>
    </span>
    <!-- Travada: no lugar da chave, o estado em palavras com o cadeado; nada parece tocável. -->
    <span
      v-if="travada"
      class="inline-flex items-center gap-1.5 px-3 text-sm font-semibold rounded-full h-8 shrink-0 bg-n-alpha-2 text-n-slate-11"
      aria-hidden="true"
      data-estado-travado
    >
      <span class="i-lucide-lock size-3.5" />
      {{
        ligada
          ? $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.LIGADO')
          : $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.DESLIGADO')
      }}
    </span>
    <span
      v-else
      class="relative inline-flex items-center h-7 transition-colors rounded-full w-12 shrink-0 motion-reduce:transition-none"
      :class="ligada ? 'bg-n-brand' : 'bg-n-slate-9'"
      aria-hidden="true"
    >
      <span
        class="absolute bg-white rounded-full shadow size-5 top-1 transition-[inset-inline-start] motion-reduce:transition-none"
        :class="ligada ? 'start-6' : 'start-1'"
      />
    </span>
  </button>
</template>
