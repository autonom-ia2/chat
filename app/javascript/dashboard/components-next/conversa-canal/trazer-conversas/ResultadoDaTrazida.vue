<script setup>
// #3326 — o fim: quantas vieram, quantas já existiam, quantas falharam e quem ficou sem resposta.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import { formatNumber } from 'dashboard/components-next/CampaignJourney/localeTag';

const props = defineProps({
  trazida: { type: Object, required: true },
});
const emit = defineEmits(['verConversas', 'deNovo', 'outroPeriodo']);

const { t, locale } = useI18n();
// Sem nenhuma trazida e com falhas, a tela é a da falha: quem decide é o TrazerConversas.
const nada = computed(() => !props.trazida.trazidas);
const numeros = computed(() =>
  [
    [
      t('CONVERSA_CANAL.TRAZER_CONVERSAS.PRONTO.TRAZIDAS'),
      props.trazida.trazidas,
    ],
    [
      t('CONVERSA_CANAL.TRAZER_CONVERSAS.PRONTO.JA_ESTAVAM'),
      props.trazida.ja_existiam,
    ],
    [
      t('CONVERSA_CANAL.TRAZER_CONVERSAS.PRONTO.NAO_VIERAM'),
      props.trazida.falharam,
    ],
  ].map(([nome, valor]) => ({
    nome,
    valor: formatNumber(valor, locale.value),
  }))
);
const contar = (chave, n) =>
  t(`CONVERSA_CANAL.TRAZER_CONVERSAS.PRONTO.${chave}`, { n }, n);
</script>

<template>
  <div class="flex flex-col items-center gap-4 text-center">
    <span
      class="size-8"
      :class="
        nada
          ? 'i-lucide-inbox text-n-slate-10'
          : 'i-lucide-circle-check text-n-teal-11'
      "
      aria-hidden="true"
    />
    <h3 role="status" class="mb-0 text-base font-medium text-n-slate-12">
      {{
        nada
          ? t('CONVERSA_CANAL.TRAZER_CONVERSAS.PRONTO.NADA')
          : t('CONVERSA_CANAL.TRAZER_CONVERSAS.PRONTO.TITULO')
      }}
    </h3>
    <p v-if="nada" class="max-w-md mb-0 text-sm text-balance text-n-slate-11">
      {{ t('CONVERSA_CANAL.TRAZER_CONVERSAS.PRONTO.NADA_AJUDA') }}
    </p>
    <template v-else>
      <p
        v-if="trazida.sem_resposta"
        class="flex w-full max-w-sm gap-2 mb-0 text-sm font-medium text-start text-n-slate-12"
      >
        <span
          class="i-lucide-message-circle mt-0.5 size-4 shrink-0 text-n-amber-11"
          aria-hidden="true"
        />
        {{ contar('SEM_RESPOSTA', trazida.sem_resposta) }}
      </p>
      <dl
        class="w-full max-w-sm mb-0 border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <div
          v-for="(numero, indice) in numeros"
          :key="numero.nome"
          class="flex items-baseline justify-between gap-3 px-4 py-2.5"
        >
          <dt class="text-sm font-normal text-n-slate-12">{{ numero.nome }}</dt>
          <dd
            class="mb-0 tabular-nums text-n-slate-12"
            :class="indice ? 'text-sm' : 'text-lg font-semibold'"
          >
            {{ numero.valor }}
          </dd>
        </div>
      </dl>
      <p
        v-if="trazida.sem_arquivo"
        class="flex w-full max-w-sm gap-2 mb-0 text-sm text-start text-n-slate-12"
      >
        <span
          class="i-lucide-image-off mt-0.5 size-4 shrink-0 text-n-slate-11"
          aria-hidden="true"
        />
        {{ contar('MIDIAS', trazida.sem_arquivo) }}
      </p>
      <p class="w-full max-w-sm mb-0 text-sm text-start text-n-slate-11">
        {{ t('CONVERSA_CANAL.TRAZER_CONVERSAS.PRONTO.FALTOU') }}
      </p>
    </template>
    <div
      class="flex flex-col w-full gap-2 sm:w-auto sm:flex-row-reverse sm:justify-center"
    >
      <Button
        class="min-h-11"
        :label="t('CONVERSA_CANAL.TRAZER_CONVERSAS.PRONTO.VER')"
        @click="emit('verConversas')"
      />
      <Button
        class="min-h-11"
        variant="ghost"
        color="slate"
        :label="
          nada
            ? t('CONVERSA_CANAL.TRAZER_CONVERSAS.PRONTO.OUTRO')
            : t('CONVERSA_CANAL.TRAZER_CONVERSAS.PRONTO.DE_NOVO')
        "
        @click="nada ? emit('outroPeriodo') : emit('deNovo')"
      />
    </div>
  </div>
</template>
