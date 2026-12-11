<script setup>
// #3669 (tela 21) — o celular conectado e a chave que liga e desliga a resposta por ele. Desligar não desconecta: o celular
// continua em Aparelhos conectados e volta sem QR Code.
import { useI18n } from 'vue-i18n';
import ChaveDaParte from '../ChaveDaParte.vue';
import ComoSaiAResposta from './ComoSaiAResposta.vue';

defineProps({
  ligado: { type: Boolean, default: false },
  numero: { type: String, default: '' },
  enviadas: { type: Number, default: 0 },
  mudando: { type: Boolean, default: false },
  naoMudou: { type: Boolean, default: false },
});
const emit = defineEmits(['update:ligado']);

const { t } = useI18n();
</script>

<template>
  <section
    data-celular-ligado
    class="flex flex-col gap-5 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6 sm:p-6"
  >
    <header
      class="grid grid-cols-[minmax(0,1fr)_auto] items-start gap-x-4 gap-y-1"
    >
      <h3
        id="d24-ligado-titulo"
        class="m-0 text-lg font-semibold text-n-slate-12"
      >
        {{ t('CANAL_24H.LIGADO.TITULO') }}
      </h3>
      <p
        id="d24-ligado-apoio"
        class="col-span-2 row-start-2 m-0 text-sm sm:col-span-1 text-n-slate-11"
      >
        {{ t('CANAL_24H.LIGADO.APOIO') }}
      </p>
      <div
        class="flex items-center col-start-2 row-start-1 gap-1 -my-2 shrink-0"
      >
        <span class="text-sm font-semibold text-n-slate-12" aria-hidden="true">
          {{
            mudando
              ? t('CANAL_24H.LIGADO.MUDANDO')
              : ligado
                ? t('CANAL_24H.LIGADO.LIGADO')
                : t('CANAL_24H.LIGADO.DESLIGADO')
          }}
        </span>
        <ChaveDaParte
          data-chave-24h
          :ligada="ligado"
          rotulo-id="d24-ligado-titulo"
          texto-id="d24-ligado-apoio"
          :travada="mudando"
          @update:ligada="valor => emit('update:ligado', valor)"
        />
      </div>
    </header>

    <p
      v-if="naoMudou"
      data-nao-mudou
      role="alert"
      class="flex items-start gap-2 px-4 py-3 m-0 text-sm rounded-xl bg-n-ruby-2 ring-1 ring-inset ring-n-ruby-6 text-n-slate-12"
    >
      <span
        class="i-lucide-circle-alert size-4 mt-0.5 shrink-0 text-n-ruby-11"
        aria-hidden="true"
      />
      {{ t('CANAL_24H.LIGADO.NAO_MUDOU') }}
    </p>

    <div
      v-if="ligado"
      data-ligado-ok
      class="flex items-start gap-3 px-4 py-4 rounded-xl bg-n-teal-2 ring-1 ring-inset ring-n-teal-6"
      role="status"
    >
      <span
        class="grid shrink-0 rounded-lg size-8 place-items-center bg-n-solid-1 text-n-teal-11"
        aria-hidden="true"
      >
        <span class="i-lucide-check size-4" />
      </span>
      <span class="flex flex-col gap-0.5">
        <span class="text-base font-semibold text-n-slate-12">
          {{
            numero
              ? t('CANAL_24H.LIGADO.OK_TITULO', { numero })
              : t('CANAL_24H.LIGADO.OK_TITULO_SEM_NUMERO')
          }}
        </span>
        <span class="text-sm text-n-slate-11">
          {{ t('CANAL_24H.LIGADO.OK_TEXTO', { n: enviadas }, enviadas) }}
        </span>
      </span>
    </div>
    <div
      v-else
      data-desligado
      class="flex items-start gap-3 px-4 py-4 rounded-xl bg-n-slate-2 ring-1 ring-inset ring-n-slate-6"
      role="status"
    >
      <span
        class="grid shrink-0 rounded-lg size-8 place-items-center bg-n-solid-1 text-n-slate-11"
        aria-hidden="true"
      >
        <span class="i-lucide-circle-pause size-4" />
      </span>
      <span class="flex flex-col gap-0.5">
        <span class="text-base font-semibold text-n-slate-12">
          {{ t('CANAL_24H.LIGADO.DESLIGADO_TITULO') }}
        </span>
        <span class="text-sm text-n-slate-11">
          {{ t('CANAL_24H.LIGADO.DESLIGADO_TEXTO') }}
        </span>
      </span>
    </div>

    <ComoSaiAResposta :desligado="!ligado" />

    <p class="m-0 text-sm text-n-slate-11">
      {{ t('CANAL_24H.LIGADO.DICA_14') }}
    </p>
  </section>
</template>
