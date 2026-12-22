<script setup>
import { computed } from 'vue';
import Button from 'dashboard/components-next/button/Button.vue';

// #4039: o último passo de quem deixou o cuidado só no comentário. Diz, antes de guardar, o que a pessoa que comentar perde: há gente na
// fila para receber no privado, ou o post promete mandar algo (quem lê a legenda é a IA, no servidor). Não trava: guardar assim continua
// valendo. Valendo os dois, só o da fila aparece: é o que acontece na hora. Onde a rede não libera o privado, diz o que vai acontecer,
// sem botão. A leitura da legenda chega depois da tela: a região viva já existe, e o leitor de tela anuncia o aviso. O contorno deixa o azul cheio para o botão de guardar.
const props = defineProps({
  // Quantas pessoas esperam na fila do limite por hora.
  naFila: { type: Number, default: 0 },
  promete: { type: Boolean, default: false },
  privadoLiberado: { type: Boolean, default: true },
  noAnuncio: { type: Boolean, default: false },
});

const emit = defineEmits(['ligar']);

const KEY = 'META_ADS_COMMENTS_AI.SEM_PRIVADO';
const caso = computed(() => {
  if (props.privadoLiberado && props.naFila) return 'QUEUE';
  if (!props.promete) return null;
  return props.privadoLiberado ? 'PROMISE' : 'NOT_HERE';
});
const ICONES = {
  QUEUE: 'i-lucide-clock',
  PROMISE: 'i-lucide-gift',
  NOT_HERE: 'i-lucide-info',
};
const titulo = computed(() =>
  caso.value === 'QUEUE'
    ? 'QUEUE.TITLE'
    : `TITLE_${props.noAnuncio ? 'AD' : 'POST'}`
);
</script>

<template>
  <div role="status" aria-live="polite" class="[&:empty]:-mb-5">
    <div
      v-if="caso"
      :data-ia-sem-privado="caso"
      class="flex items-start gap-3 rounded-xl p-4 ring-1 ring-inset"
      :class="
        caso === 'NOT_HERE'
          ? 'bg-n-blue-2 ring-n-blue-4'
          : 'bg-n-amber-2 ring-n-amber-6'
      "
    >
      <span
        class="flex size-9 shrink-0 items-center justify-center rounded-lg bg-n-solid-1"
        :class="caso === 'NOT_HERE' ? 'text-n-blue-11' : 'text-n-amber-11'"
      >
        <span class="size-5" :class="ICONES[caso]" aria-hidden="true" />
      </span>
      <div class="flex min-w-0 flex-1 flex-col items-start gap-1">
        <p
          class="m-0 text-pretty text-base font-semibold leading-6 text-n-slate-12"
        >
          {{ $t(`${KEY}.${titulo}`, { count: naFila }, naFila) }}
        </p>
        <p class="m-0 text-pretty text-sm leading-6 text-n-slate-12">
          {{ $t(`${KEY}.${caso}.TEXT`, naFila) }}
        </p>
        <Button
          v-if="caso !== 'NOT_HERE'"
          data-ia-sem-privado-ligar
          variant="outline"
          :icon="caso === 'QUEUE' ? 'i-lucide-check' : 'i-lucide-arrow-right'"
          :label="$t(`${KEY}.${caso}.BUTTON`)"
          class="mt-2 !min-h-11 w-full !rounded-xl !bg-n-solid-1 sm:w-auto"
          @click="emit('ligar')"
        />
      </div>
    </div>
  </div>
</template>
