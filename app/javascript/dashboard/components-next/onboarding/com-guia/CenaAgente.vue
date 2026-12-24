<script setup>
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAparecer } from './useAparecer';
import { tempoDeLeitura } from './leitura';

// O ensaio: o Guia faz o cliente e o agente responde de verdade.
const props = defineProps({
  agente: { type: Object, required: true },
  empresa: { type: String, default: '' },
  falas: { type: Array, required: true },
  // O ensaio ainda está vindo.
  esperando: { type: Boolean, default: false },
  parado: { type: Boolean, default: false },
});

const emit = defineEmits(['pronta', 'apontar']);

const { t } = useI18n();
const baloes = ref([]);

const LETRA = 140;
const ENTRADA = 350;
const ESCREVENDO = 700;
// Resposta comprida não segura a cena: dá para ler e seguir.
const LEITURA_MAXIMA = 5000;

const mensagens = computed(() =>
  props.falas.flatMap(({ pergunta, resposta }) => [
    { texto: pergunta },
    { texto: resposta, doAgente: true },
  ])
);
const letras = computed(() => props.agente.nome.length);

const { mostradas } = useAparecer(
  () => [
    ...[...props.agente.nome].map(() => LETRA),
    ...mensagens.value.map(({ doAgente }, indice) => {
      const anterior = mensagens.value[indice - 1]?.texto;
      const leitura = Math.min(tempoDeLeitura(anterior), LEITURA_MAXIMA);
      return ENTRADA + leitura + (doAgente ? ESCREVENDO : 0);
    }),
  ],
  () => props.parado,
  { aoTerminar: () => emit('pronta') }
);

const visiveis = computed(() =>
  mensagens.value.slice(0, Math.max(mostradas.value - letras.value, 0))
);
const escrevendo = computed(() =>
  mensagens.value.length
    ? visiveis.value.length > 0 &&
      mensagens.value[visiveis.value.length]?.doAgente === true
    : props.esperando
);

watch(visiveis, async lista => {
  await nextTick();
  const el = baloes.value[lista.length - 1];
  if (!el) return;
  emit('apontar', { el, x: 0.5 });
});

const BALAO =
  'mb-0 w-fit max-w-[90%] whitespace-pre-line break-words rounded-2xl px-3 py-2 text-base text-n-slate-12 motion-safe:animate-fade-in-up md:max-w-[80%] md:px-4 md:py-3';
</script>

<template>
  <div
    class="md:rounded-2xl md:border md:border-n-weak md:bg-n-solid-1 md:p-6 dark:md:border-n-strong dark:md:bg-n-solid-2 md:shadow-sm md:baixa:grid md:baixa:grid-cols-[12.5rem_1fr] md:baixa:gap-6 md:baixa:py-4"
  >
    <div
      class="flex items-center gap-3 md:gap-4 md:baixa:flex-col md:baixa:items-start md:baixa:gap-3"
    >
      <span
        class="grid size-12 shrink-0 place-items-center rounded-full bg-n-heroi text-white md:size-16 dark:bg-n-heroi-escuro"
      >
        <span class="i-lucide-bot size-7" aria-hidden="true" />
      </span>
      <div class="min-w-0">
        <h1
          class="mb-0 min-h-7 text-xl font-semibold leading-7 text-n-slate-12 md:text-[1.375rem]"
          :aria-label="agente.nome"
        >
          <span aria-hidden="true">{{ agente.nome.slice(0, mostradas) }}</span>
        </h1>
        <p v-if="empresa" class="mb-0 text-base text-n-slate-11">
          {{ empresa }}
        </p>
      </div>
    </div>
    <div class="mt-4 flex flex-col gap-2 md:mt-6 md:gap-3 md:baixa:mt-0">
      <p
        v-for="(mensagem, indice) in visiveis"
        :key="indice"
        :ref="el => (baloes[indice] = el)"
        :class="[
          BALAO,
          mensagem.doAgente
            ? 'self-end bg-n-blue-3 rounded-ee'
            : 'self-start bg-n-slate-3 rounded-es dark:md:bg-n-solid-3',
        ]"
      >
        <small
          class="hidden text-[0.8125rem] font-semibold text-n-slate-11 md:block"
        >
          {{
            mensagem.doAgente
              ? agente.nome
              : t('ONBOARDING_TRAIL.COM_GUIA.AGENTE.CLIENTE')
          }}
        </small>
        {{ mensagem.texto }}
      </p>
      <p
        v-if="escrevendo"
        class="mb-0 flex h-11 items-center gap-1 self-end rounded-2xl rounded-ee bg-n-blue-3 px-4"
      >
        <span class="sr-only">
          {{ t('ONBOARDING_TRAIL.COM_GUIA.AGENTE.ESCREVENDO') }}
        </span>
        <span
          v-for="ponto in 3"
          :key="ponto"
          class="size-1.5 rounded-full bg-n-slate-11 motion-safe:animate-pulse"
          aria-hidden="true"
        />
      </p>
    </div>
  </div>
</template>
