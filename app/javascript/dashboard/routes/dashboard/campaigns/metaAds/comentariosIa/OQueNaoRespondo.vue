<script setup>
import { computed, nextTick, ref } from 'vue';
import Button from 'dashboard/components-next/button/Button.vue';
import { useProximaLigada } from 'dashboard/components-next/contato-relacao/useProximaLigada';
import { FRASE_DO_DONO_LIMIT } from './useCuidado';

// O que a IA não responde, à vista antes de ligar: o que ela já separa sozinha, sem ninguém configurar (as decisões do
// Classificador e o que o agente não sabe), e o assunto que só esta empresa quer responder pessoalmente.
const props = defineProps({
  noComentario: { type: Boolean, default: false },
  // Sem a IA escrevendo, não há assunto a deixar de fora.
  escreve: { type: Boolean, default: false },
});
const emit = defineEmits(['change']);
const assunto = defineModel({ type: String, required: true });

const KEY = 'META_ADS_COMMENTS_AI.NAO_RESPONDO';
const SOZINHA = [
  { key: 'COMPLAINT', icon: 'i-lucide-hand' },
  { key: 'CLOSE', icon: 'i-lucide-heart-handshake', quemFala: true },
  { key: 'CUSTOMER', icon: 'i-lucide-badge-check', quemFala: true },
  { key: 'UNKNOWN', icon: 'i-lucide-circle-help' },
  { key: 'PUBLIC', icon: 'i-lucide-lock-keyhole', publico: true },
  { key: 'SPAM', icon: 'i-lucide-eye-off' },
  { key: 'PRAISE', icon: 'i-lucide-smile' },
];
// #4009: saber se quem comentou é próximo ou já é cliente depende da chave da conta.
const proximaLigada = useProximaLigada();
const linhas = computed(() =>
  SOZINHA.filter(
    linha =>
      (!linha.publico || props.noComentario) &&
      (!linha.quemFala || proximaLigada.value)
  )
);
const raiz = ref(null);
const editando = ref(false);
const antes = ref('');
const longo = computed(() => assunto.value.trim().length > FRASE_DO_DONO_LIMIT);
const abrir = async () => {
  antes.value = assunto.value.trim();
  editando.value = true;
  await nextTick();
  raiz.value?.querySelector('[data-ia-assunto-campo]')?.focus();
};
const pronto = async () => {
  if (longo.value) return;
  editando.value = false;
  if (assunto.value.trim() !== antes.value) emit('change');
  await nextTick();
  raiz.value?.querySelector('[data-ia-assunto-abrir]')?.focus();
};
</script>

<template>
  <section ref="raiz" data-ia-nao-respondo class="flex flex-col gap-2">
    <h4 class="m-0 text-base font-semibold text-n-slate-12">
      {{ $t(`${KEY}.TITLE`) }}
    </h4>
    <div
      class="flex flex-col gap-3 rounded-xl p-4 ring-1 ring-inset ring-n-weak"
    >
      <ul class="m-0 flex list-none flex-col gap-3 p-0 text-sm leading-6">
        <li
          v-for="linha in linhas"
          :key="linha.key"
          class="flex items-start gap-3"
        >
          <span
            class="mt-1 size-4 shrink-0 text-n-slate-11"
            :class="linha.icon"
            aria-hidden="true"
          />
          <p class="m-0 text-n-slate-11">
            <span class="font-medium text-n-slate-12">
              {{ $t(`${KEY}.${linha.key}.WHAT`) }}
            </span>
            {{ $t(`${KEY}.${linha.key}.THEN`) }}
          </p>
        </li>
        <li
          v-if="escreve && assunto.trim() && !editando"
          data-ia-assunto
          class="flex items-start gap-3"
        >
          <span
            class="i-lucide-user-round mt-1 size-4 shrink-0 text-n-blue-11"
            aria-hidden="true"
          />
          <p class="m-0 min-w-0 break-words text-n-slate-11">
            <span class="font-medium text-n-slate-12">
              {{ $t(`${KEY}.YOURS.WHAT`, { assunto: assunto.trim() }) }}
            </span>
            {{ $t(`${KEY}.YOURS.THEN`) }}
          </p>
        </li>
      </ul>
      <div
        v-if="editando"
        class="flex flex-col gap-2 rounded-xl bg-n-alpha-1 p-3"
      >
        <label
          for="ia-assunto"
          class="flex flex-col gap-1 text-sm font-semibold text-n-slate-12"
        >
          {{ $t(`${KEY}.LABEL`) }}
          <span class="font-normal leading-6 text-n-slate-11">
            {{ $t(`${KEY}.HINT`) }}
          </span>
        </label>
        <input
          id="ia-assunto"
          v-model="assunto"
          type="text"
          data-ia-assunto-campo
          :aria-invalid="longo"
          :placeholder="$t(`${KEY}.PLACEHOLDER`)"
          class="!mb-0 min-h-11 w-full rounded-xl !bg-n-solid-1 px-3 py-2 text-base leading-6 text-n-slate-12 ring-1 ring-inset ring-n-weak focus:outline-none focus:ring-2 focus:ring-n-brand"
          @keydown.enter.prevent="pronto"
        />
        <p
          v-if="longo"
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
          data-ia-assunto-pronto
          variant="faded"
          color="slate"
          class="!min-h-11 w-fit !rounded-xl"
          :label="$t('META_ADS_COMMENTS_AI.AJUSTES.DONE')"
          :disabled="longo"
          @click="pronto"
        />
      </div>
      <button
        v-else-if="escreve"
        type="button"
        data-ia-assunto-abrir
        class="inline-flex min-h-11 w-fit items-center gap-2 rounded-lg border-0 bg-transparent px-0 text-sm font-medium text-n-blue-11 hover:underline focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand"
        @click="abrir"
      >
        <span
          class="size-4"
          :class="assunto.trim() ? 'i-lucide-pencil' : 'i-lucide-plus'"
          aria-hidden="true"
        />
        {{ $t(`${KEY}.${assunto.trim() ? 'CHANGE' : 'ADD'}`) }}
      </button>
    </div>
  </section>
</template>
