<script setup>
// #3326 — trazendo: até que dia já veio. A pessoa pode sair da tela.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import { formatNumber } from 'dashboard/components-next/CampaignJourney/localeTag';
import { dia, periodoCurto } from './periodo';

const props = defineProps({
  trazida: { type: Object, required: true },
  fuso: { type: String, required: true },
  // Nome da caixa, quando a tela é a aba Conexão dela.
  caixa: { type: String, default: '' },
});
const emit = defineEmits(['verConversas']);

const { t, locale } = useI18n();
const naFila = computed(() => props.trazida.situacao === 'fila');
// O motor entrega da mais antiga para a mais nova: o dia em que está mostra quanto falta, sem precisar do total.
const parte = computed(() => {
  const { de, ate, chegou_em: chegouEm } = props.trazida;
  if (naFila.value || !chegouEm) return 0;
  return Math.min(Math.round(((chegouEm - de) / (ate - de)) * 100), 100);
});
const ate = computed(() =>
  props.trazida.chegou_em
    ? t('CONVERSA_CANAL.TRAZER_CONVERSAS.ANDAMENTO.ATE', {
        dia: dia(props.trazida.chegou_em, {
          fuso: props.fuso,
          locale: locale.value,
        }),
      })
    : ''
);
const mensagens = computed(() =>
  t(
    'CONVERSA_CANAL.TRAZER_CONVERSAS.ANDAMENTO.MENSAGENS',
    { n: formatNumber(props.trazida.trazidas, locale.value) },
    props.trazida.trazidas
  )
);
</script>

<template>
  <div class="flex flex-col items-center gap-3 text-center">
    <span
      class="size-8 text-n-slate-10"
      :class="
        naFila
          ? 'i-lucide-clock'
          : 'i-lucide-loader-circle animate-spin motion-reduce:animate-none'
      "
      aria-hidden="true"
    />
    <h3 role="status" class="mb-0 text-base font-medium text-n-slate-12">
      {{
        naFila
          ? t('CONVERSA_CANAL.TRAZER_CONVERSAS.ANDAMENTO.FILA')
          : t('CONVERSA_CANAL.TRAZER_CONVERSAS.ANDAMENTO.TITULO')
      }}
    </h3>
    <p v-if="naFila" class="max-w-md mb-0 text-sm text-balance text-n-slate-12">
      {{
        t('CONVERSA_CANAL.TRAZER_CONVERSAS.ANDAMENTO.QUAIS', {
          periodo: periodoCurto(trazida, { fuso, locale, t }),
        })
      }}
    </p>
    <div v-if="!naFila" class="flex flex-col w-full max-w-sm gap-2">
      <div
        role="progressbar"
        :aria-valuenow="parte"
        aria-valuemin="0"
        aria-valuemax="100"
        :aria-label="t('CONVERSA_CANAL.TRAZER_CONVERSAS.ANDAMENTO.TITULO')"
        :aria-valuetext="ate"
        class="w-full h-2 overflow-hidden rounded-full bg-n-alpha-2"
      >
        <div
          class="h-full rounded-full bg-n-brand transition-[width] duration-500 motion-reduce:transition-none"
          :style="{ width: `${parte}%` }"
        />
      </div>
      <div
        class="flex flex-col gap-1 text-sm sm:flex-row sm:justify-between sm:gap-3 text-n-slate-11"
      >
        <span>{{ ate }}</span>
        <span class="tabular-nums">{{ mensagens }}</span>
      </div>
    </div>
    <p class="max-w-md mb-0 text-sm text-balance text-n-slate-11">
      {{ t('CONVERSA_CANAL.TRAZER_CONVERSAS.ANDAMENTO.PODE_SAIR') }}
      <br />
      {{
        caixa
          ? t('CONVERSA_CANAL.TRAZER_CONVERSAS.ANDAMENTO.VOLTE_NA_ABA', {
              caixa,
            })
          : t('CONVERSA_CANAL.TRAZER_CONVERSAS.ANDAMENTO.VOLTE')
      }}
    </p>
    <Button
      class="w-full min-h-11 sm:w-auto"
      variant="outline"
      color="slate"
      :label="t('CONVERSA_CANAL.TRAZER_CONVERSAS.PRONTO.VER')"
      @click="emit('verConversas')"
    />
  </div>
</template>
