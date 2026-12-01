<script setup>
import { useI18n } from 'vue-i18n';

// #3298 — como a mensagem de retorno sai: do jeito que o cliente conversa
// (áudio para quem manda áudio), sempre texto ou sempre áudio. `vozPronta` é
// falso quando a conta não tem a própria chave de IA: aí o áudio não sai.
defineProps({
  nome: { type: String, required: true },
  vozPronta: { type: Boolean, default: true },
});

const formato = defineModel({ type: String, default: 'cliente' });

const { t } = useI18n();
const R = 'CRM_FUNIL.RETORNO.FORMATO';
const FORMATOS = [
  { valor: 'cliente', icone: 'i-lucide-repeat-2' },
  { valor: 'texto', icone: 'i-lucide-message-square-text' },
  { valor: 'audio', icone: 'i-lucide-mic' },
];
</script>

<template>
  <section
    data-como-mandar
    class="flex flex-col gap-4 rounded-2xl border border-n-weak bg-n-solid-1 p-4 sm:p-5"
  >
    <h5
      :id="`${nome}-label`"
      class="mb-0 text-base font-semibold text-n-slate-12"
    >
      {{ t(`${R}.TITULO`) }}
    </h5>
    <div
      class="grid gap-3 sm:grid-cols-3"
      role="radiogroup"
      :aria-labelledby="`${nome}-label`"
    >
      <label
        v-for="item in FORMATOS"
        :key="item.valor"
        :data-formato="item.valor"
        class="relative flex min-h-11 cursor-pointer items-start gap-3 rounded-2xl border-2 p-4 pe-11 transition focus-within:outline focus-within:outline-2 focus-within:outline-offset-2 focus-within:outline-n-brand sm:flex-col sm:gap-2"
        :class="
          formato === item.valor
            ? 'border-n-blue-8 bg-n-blue-2'
            : 'border-n-weak bg-n-solid-1 hover:border-n-slate-7'
        "
      >
        <input
          v-model="formato"
          type="radio"
          :name="nome"
          :value="item.valor"
          class="sr-only"
        />
        <span
          class="absolute end-4 top-4 grid size-5 place-items-center rounded-full border-2"
          :class="
            formato === item.valor
              ? 'border-n-blue-9 bg-n-blue-9 text-white'
              : 'border-n-slate-7'
          "
          aria-hidden="true"
        >
          <span v-if="formato === item.valor" class="i-lucide-check size-3" />
        </span>
        <span
          class="grid size-9 shrink-0 place-items-center rounded-xl"
          :class="
            formato === item.valor
              ? 'bg-n-blue-9 text-white'
              : 'bg-n-alpha-2 text-n-slate-11'
          "
          aria-hidden="true"
        >
          <span class="size-5" :class="item.icone" />
        </span>
        <span class="flex min-w-0 flex-col gap-1">
          <span class="text-base font-semibold text-n-slate-12">
            {{ t(`${R}.OPCOES.${item.valor}.TITULO`) }}
          </span>
          <span
            v-if="item.valor === 'cliente'"
            class="w-fit rounded-full bg-n-teal-3 px-2 py-0.5 text-xs font-medium text-n-teal-11"
          >
            {{ t(`${R}.RECOMENDADO`) }}
          </span>
          <span class="text-sm text-n-slate-11">
            {{ t(`${R}.OPCOES.${item.valor}.TEXTO`) }}
          </span>
        </span>
      </label>
    </div>
    <p
      v-if="formato !== 'texto' && !vozPronta"
      data-sem-chave
      class="mb-0 flex items-start gap-2 rounded-xl bg-n-amber-2 p-3 text-sm text-n-amber-11"
    >
      <span
        class="i-lucide-key-round mt-0.5 size-4 shrink-0"
        aria-hidden="true"
      />
      {{ t(`${R}.SEM_CHAVE`) }}
    </p>
    <p
      v-else-if="formato !== 'texto'"
      class="mb-0 flex items-start gap-2 rounded-xl bg-n-alpha-2 p-3 text-sm text-n-slate-11"
    >
      <span
        class="i-lucide-info mt-0.5 size-4 shrink-0 text-n-slate-10"
        aria-hidden="true"
      />
      {{ t(`${R}.QUANDO_TEXTO`) }}
    </p>
  </section>
</template>
