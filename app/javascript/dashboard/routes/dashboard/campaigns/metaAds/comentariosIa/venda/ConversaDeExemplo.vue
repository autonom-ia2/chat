<script setup>
import { computed } from 'vue';
import MensagemFinal from '../MensagemFinal.vue';

// "A conversa fica assim" (#4010): a pessoa à esquerda, quem responde à direita. A primeira mensagem é a da dona, com o material; o resto é o
// exemplo que a IA escreveu com o que ela vende.
const props = defineProps({
  nome: { type: String, required: true },
  // { message, button, file, perfil } ou null.
  primeira: { type: Object, default: null },
  // { person, reply } ou null.
  exemplo: { type: Object, default: null },
  escrevendo: { type: Boolean, default: false },
  // Com o exemplo à vista, a primeira mensagem só cabe na tela larga.
  larga: { type: Boolean, default: false },
});
const KEY = 'META_ADS_COMMENTS_AI.VENDA.CONVERSA';
const comPrimeira = computed(
  () =>
    Boolean(props.primeira) &&
    (props.larga || !(props.exemplo || props.escrevendo))
);
const nota = computed(() =>
  comPrimeira.value ? 'NOTA_DELA' : 'NOTA_DO_AGENTE'
);
const DELA =
  'm-0 w-fit max-w-[86%] self-start whitespace-pre-line break-words rounded-2xl rounded-bl-md bg-n-alpha-2 px-4 py-2 text-base leading-6 text-n-slate-12';
const DO_AGENTE =
  'm-0 w-fit max-w-[86%] self-end whitespace-pre-line break-words rounded-2xl rounded-br-md bg-n-blue-10 px-4 py-2 text-base leading-6 text-white';
</script>

<template>
  <div class="flex flex-col gap-4">
    <div class="flex flex-col gap-2">
      <p class="m-0 text-base font-semibold leading-6 text-n-slate-12">
        {{ $t(`${KEY}.TITULO`) }}
      </p>
      <p
        v-if="comPrimeira || exemplo || escrevendo"
        class="m-0 text-base leading-6 text-n-slate-11"
      >
        {{ $t(`${KEY}.${nota}`, { nome }) }}
      </p>
    </div>
    <div class="flex flex-col gap-2" :aria-busy="escrevendo">
      <template v-if="comPrimeira">
        <p :class="DELA">{{ $t(`${KEY}.COMENTARIO`) }}</p>
        <MensagemFinal
          data-venda-primeira
          class="!bg-n-blue-10 !px-2.5 !text-base !leading-6"
          :message="primeira.message"
          :button="primeira.button"
          :file="primeira.file"
          :perfil="primeira.perfil"
          direto
          azul
        />
      </template>
      <span
        v-if="escrevendo"
        role="status"
        :aria-label="$t(`${KEY}.ESCREVENDO`, { nome })"
        data-venda-escrevendo
        class="inline-flex min-h-10 w-fit items-center gap-2 self-end rounded-2xl rounded-br-md bg-n-blue-10 px-4"
      >
        <span
          v-for="ponto in 3"
          :key="ponto"
          class="size-2 rounded-full bg-white motion-safe:animate-pulse"
        />
      </span>
      <template v-else-if="exemplo">
        <p data-venda-pessoa :class="DELA">{{ exemplo.person }}</p>
        <p data-venda-resposta :class="DO_AGENTE">{{ exemplo.reply }}</p>
      </template>
    </div>
  </div>
</template>
