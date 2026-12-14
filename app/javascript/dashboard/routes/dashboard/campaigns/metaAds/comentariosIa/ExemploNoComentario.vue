<script setup>
import { computed } from 'vue';

// Como fica a resposta no próprio comentário: uma pergunta do post (ou um exemplo) e o que o agente responde ali.
const props = defineProps({
  // { author, text, network, answer } ou null.
  exemplo: { type: Object, default: null },
});
const KEY = 'META_ADS_COMMENTS_AI.MODO.SEE';
const quem = computed(() =>
  props.exemplo.network === 'facebook'
    ? props.exemplo.author
    : `@${props.exemplo.author}`
);
</script>

<template>
  <section data-ia-no-comentario class="flex flex-col gap-3">
    <div
      class="flex flex-col gap-3 rounded-xl p-4 ring-1 ring-inset ring-n-weak"
    >
      <p class="m-0 text-base leading-6 text-n-slate-12">
        <span class="block text-sm font-semibold text-n-slate-11">
          {{ exemplo ? quem : $t(`${KEY}.SAMPLE_WHO`) }}
        </span>
        {{ exemplo ? exemplo.text : $t(`${KEY}.SAMPLE`) }}
      </p>
      <span
        class="inline-flex w-fit items-center gap-1.5 rounded-full bg-n-teal-3 px-3 py-1 text-sm font-semibold text-n-teal-11"
      >
        <span class="i-lucide-message-circle-reply size-4" aria-hidden="true" />
        {{ $t(`${KEY}.BADGE`) }}
      </span>
      <p
        data-ia-no-comentario-resposta
        class="m-0 w-fit rounded-2xl rounded-tl-md bg-n-alpha-2 px-4 py-2 text-sm leading-6 text-n-slate-12"
      >
        {{ exemplo ? exemplo.answer : $t(`${KEY}.SAMPLE_ANSWER`) }}
      </p>
    </div>
  </section>
</template>
