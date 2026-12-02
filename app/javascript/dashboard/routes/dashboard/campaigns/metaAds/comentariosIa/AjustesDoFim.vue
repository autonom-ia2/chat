<script setup>
import { computed, nextTick, ref } from 'vue';
import Button from 'dashboard/components-next/button/Button.vue';
import PassoParaQuem from './PassoParaQuem.vue';
import { FOR_WHOM_LIMIT, FRASE_DO_DONO_LIMIT } from './useCuidado';

// O que já vem decidido, na última tela: quem recebe no privado e o jeito de escrever.
// Tudo fechado numa linha só: quem está satisfeito só toca em "Ligar".
const props = defineProps({
  noPrivado: { type: Boolean, default: false },
  escreve: { type: Boolean, default: false },
  // Quem voltou para mudar já encontra a lista aberta.
  aberto: { type: Boolean, default: false },
});
const emit = defineEmits(['change']);
const forWhom = defineModel('forWhom', { type: String, required: true });
const temas = defineModel('temas', { type: Array, required: true });
const tom = defineModel('tom', { type: String, required: true });

const KEY = 'META_ADS_COMMENTS_AI.AJUSTES';
const FIELD =
  '!mb-0 w-full rounded-xl !bg-n-solid-1 px-3 py-2 text-base font-normal leading-6 text-n-slate-12 ring-1 ring-inset ring-n-weak focus:outline-none focus:ring-2 focus:ring-n-brand';

const linhas = computed(() =>
  [
    props.noPrivado && {
      key: 'WHO',
      icon: 'i-lucide-send',
      valor: forWhom.value,
    },
    props.escreve && {
      key: 'TONE',
      icon: 'i-lucide-pen-line',
      valor: tom.value,
    },
  ].filter(Boolean)
);
const lista = ref(props.aberto);
const dica = computed(() => {
  if (!props.escreve) return `${KEY}.HINT_WHO`;
  return props.noPrivado ? `${KEY}.HINT` : `${KEY}.HINT_COMMENT`;
});
const aberta = ref('');
const valorAntes = ref('');
const raiz = ref(null);
const valorDe = key => ({ WHO: forWhom.value, TONE: tom.value })[key].trim();
const invalido = computed(() => {
  if (!aberta.value) return false;
  const tamanho = valorDe(aberta.value).length;
  return aberta.value === 'WHO'
    ? !tamanho || tamanho > FOR_WHOM_LIMIT
    : tamanho > FRASE_DO_DONO_LIMIT;
});
const pronto = async () => {
  if (invalido.value) return;
  const { value: key } = aberta;
  const mudou = valorDe(key) !== valorAntes.value;
  aberta.value = '';
  if (mudou) emit('change');
  await nextTick();
  raiz.value?.querySelector(`[data-ia-ajuste-mudar="${key}"]`)?.focus();
};
const abrir = async key => {
  if (aberta.value) await pronto();
  if (aberta.value) return;
  valorAntes.value = valorDe(key);
  aberta.value = key;
  await nextTick();
  raiz.value
    ?.querySelector('[data-ia-ajuste-campo], [data-ia-dono-who]')
    ?.focus();
};
</script>

<template>
  <section
    v-if="linhas.length"
    ref="raiz"
    data-ia-ajustes
    class="flex flex-col rounded-xl ring-1 ring-inset ring-n-weak"
  >
    <button
      type="button"
      data-ia-ajustes-abrir
      :aria-expanded="lista"
      class="flex min-h-11 items-center gap-3 rounded-xl border-0 bg-transparent px-4 py-3 text-start hover:bg-n-alpha-1 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand"
      @click="lista = !lista"
    >
      <span class="flex min-w-0 flex-1 flex-col">
        <span class="text-base font-semibold text-n-slate-12">
          {{ $t(`${KEY}.TITLE`) }}
        </span>
        <span v-if="!lista" class="text-sm leading-6 text-n-slate-11">
          {{ $t(dica) }}
        </span>
      </span>
      <span
        class="i-lucide-chevron-down size-5 shrink-0 text-n-slate-11 transition-transform"
        :class="{ 'rotate-180': lista }"
        aria-hidden="true"
      />
    </button>
    <ul
      v-if="lista"
      class="m-0 flex list-none flex-col divide-x-0 divide-y divide-solid divide-n-weak border-0 border-t border-solid border-n-weak p-0"
    >
      <li
        v-for="linha in linhas"
        :key="linha.key"
        class="flex flex-col gap-3 px-4 py-3"
      >
        <div class="flex items-center gap-3">
          <span
            class="size-5 shrink-0 text-n-slate-11"
            :class="linha.icon"
            aria-hidden="true"
          />
          <p class="m-0 flex min-w-0 flex-1 flex-col text-sm leading-6">
            <span class="text-n-slate-11">{{ $t(`${KEY}.${linha.key}`) }}</span>
            <span
              v-if="aberta !== linha.key"
              class="break-words font-medium text-n-slate-12"
            >
              {{ linha.valor.trim() || $t(`${KEY}.TONE_EMPTY`) }}
            </span>
          </p>
          <button
            v-if="aberta !== linha.key"
            type="button"
            :data-ia-ajuste-mudar="linha.key"
            :aria-label="`${$t(`${KEY}.CHANGE`)}: ${$t(`${KEY}.${linha.key}`)}`"
            class="min-h-11 shrink-0 rounded-lg border-0 bg-transparent px-2 text-sm font-medium text-n-blue-11 hover:underline focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand"
            @click="abrir(linha.key)"
          >
            {{ $t(`${KEY}.CHANGE`) }}
          </button>
        </div>
        <template v-if="aberta === linha.key">
          <PassoParaQuem
            v-if="linha.key === 'WHO'"
            v-model:for-whom="forWhom"
            v-model:temas="temas"
          />
          <input
            v-else
            v-model="tom"
            type="text"
            data-ia-ajuste-campo
            :aria-label="$t(`${KEY}.TONE`)"
            :placeholder="$t('META_ADS_COMMENTS_AI.DONO.TONE.PLACEHOLDER')"
            :class="FIELD"
            class="min-h-11"
            @keydown.enter.prevent="pronto"
          />
          <p
            v-if="invalido && linha.key !== 'WHO'"
            role="alert"
            class="m-0 text-sm font-medium text-n-ruby-11"
          >
            {{
              $t('META_ADS_COMMENTS_AI.DONO.WHO.TOO_LONG', {
                max: FRASE_DO_DONO_LIMIT,
              })
            }}
          </p>
          <Button
            type="button"
            data-ia-ajuste-pronto
            variant="faded"
            color="slate"
            class="!min-h-11 w-fit !rounded-xl"
            :label="$t(`${KEY}.DONE`)"
            :disabled="invalido"
            @click="pronto"
          />
        </template>
      </li>
    </ul>
  </section>
</template>
