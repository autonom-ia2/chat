<script setup>
// #4012 — "Como a pessoa vê": o Direct no celular de quem nunca conversou com o canal. As perguntas ficam embaixo; tocar numa
// mostra o que acontece depois. Só desenho: nada aqui envia.
import { computed, ref, watch } from 'vue';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';

const props = defineProps({
  caixa: { type: Object, required: true },
  perguntas: { type: Array, default: () => [] },
  // Quem responde; vazio quando é a equipe.
  agente: { type: String, default: '' },
  // Ainda não está no Instagram.
  vai: { type: Boolean, default: false },
  // Ainda não sabemos quais são.
  espera: { type: Boolean, default: false },
  // A boas-vindas de quem chega pelo link: a prévia mostra a conversa já começada, com ela antes de quem responde.
  mensagem: { type: String, default: null },
});

const LARGURAS = ['w-3/5', 'w-1/2', 'w-7/12'];
const escolhida = ref('');
const peloLink = computed(() => props.mensagem !== null);
const tocada = computed(() =>
  peloLink.value ? props.perguntas[0] || '' : escolhida.value
);
const titulo = computed(() => {
  if (peloLink.value) return 'PELO_LINK';
  return props.vai ? 'VAI' : 'TITULO';
});
watch(
  () => [props.perguntas, props.espera],
  () => {
    escolhida.value = '';
  }
);
</script>

<template>
  <div class="flex flex-col gap-3" data-previa-do-direto>
    <p class="m-0 text-sm font-semibold text-n-slate-11">
      {{ $t(`INSTAGRAM_PORTAS.PREVIA.${titulo}`) }}
    </p>
    <div
      class="flex flex-col overflow-hidden shadow-lg min-h-[22rem] lg:min-h-[30rem] rounded-[2rem] bg-n-solid-1 ring-1 ring-n-strong"
      :aria-hidden="espera || undefined"
    >
      <div
        class="flex items-center gap-2 px-4 py-3 text-sm font-semibold border-b border-n-weak text-n-slate-12"
      >
        <Avatar
          :name="caixa.provider_name || caixa.name"
          :src="caixa.avatar_url"
          :size="28"
          rounded-full
        />
        <bdi class="min-w-0 truncate">
          {{ caixa.provider_name || caixa.name }}
        </bdi>
      </div>
      <div class="flex flex-col justify-end flex-1 gap-3 p-4">
        <template v-if="espera">
          <span
            v-for="largura in LARGURAS"
            :key="largura"
            class="self-end h-10 rounded-2xl bg-n-slate-3"
            :class="largura"
          />
        </template>
        <template v-else-if="tocada || peloLink">
          <p
            v-if="tocada"
            class="self-end m-0 px-3.5 py-2 text-sm text-white rounded-2xl rounded-ee-md max-w-[92%] bg-n-violet-9 [overflow-wrap:anywhere]"
            data-tocada
          >
            {{ tocada }}
          </p>
          <p
            v-if="mensagem"
            class="self-start m-0 px-3.5 py-2 text-sm whitespace-pre-line rounded-2xl rounded-es-md max-w-[92%] bg-n-alpha-2 text-n-slate-12 [overflow-wrap:anywhere]"
            data-boas-vindas
          >
            {{ mensagem }}
          </p>
          <p
            v-if="agente"
            class="self-start m-0 px-3.5 py-2 text-sm italic rounded-2xl rounded-es-md max-w-[88%] bg-n-alpha-2 text-n-slate-11 [overflow-wrap:anywhere]"
          >
            {{ $t('INSTAGRAM_PORTAS.PREVIA.ESCREVENDO', { agente }) }}
          </p>
          <p v-else class="m-0 text-sm text-center text-n-slate-11">
            {{ $t('INSTAGRAM_PORTAS.PREVIA.EQUIPE') }}
          </p>
        </template>
        <template v-else>
          <button
            v-for="(pergunta, indice) in perguntas"
            :key="`${indice}-${pergunta}`"
            type="button"
            data-tocar
            class="self-end min-h-11 px-3.5 py-2.5 text-sm font-medium transition text-start rounded-2xl max-w-[92%] text-n-slate-12 ring-1 ring-inset ring-n-slate-7 hover:bg-n-alpha-2 [overflow-wrap:anywhere] focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
            @click="escolhida = pergunta"
          >
            {{ pergunta }}
          </button>
        </template>
      </div>
      <p
        class="px-4 py-2.5 m-0 mx-4 mb-4 text-sm rounded-full ring-1 ring-inset ring-n-slate-7 text-n-slate-11"
        aria-hidden="true"
      >
        {{ $t('INSTAGRAM_PORTAS.PREVIA.CAMPO') }}
      </p>
    </div>
    <button
      v-if="escolhida && !peloLink"
      type="button"
      data-ver-de-novo
      class="inline-flex items-center self-start gap-1.5 px-2 -mx-2 text-sm font-semibold rounded-lg min-h-11 text-n-blue-11 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
      @click="escolhida = ''"
    >
      <span class="i-lucide-undo-2 size-4" aria-hidden="true" />
      {{ $t('INSTAGRAM_PORTAS.PREVIA.DE_NOVO') }}
    </button>
    <p
      v-else-if="!espera && !peloLink && perguntas.length"
      class="m-0 text-sm text-n-slate-11"
    >
      {{ $t('INSTAGRAM_PORTAS.PREVIA.DICA') }}
    </p>
  </div>
</template>
