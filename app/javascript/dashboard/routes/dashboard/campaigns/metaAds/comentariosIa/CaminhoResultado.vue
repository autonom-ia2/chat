<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { intlLocale } from '../metaAdsHelpers';

// O resultado de "Só quem me segue": quantas pessoas começaram a seguir, e onde cada uma está no caminho.
// path: { asked, tapped, received, new_followers }.
const props = defineProps({
  path: { type: Object, required: true },
  // No anúncio nas duas redes: quantas receberam direto, no Facebook.
  facebook: { type: Number, default: 0 },
});

const { locale, t } = useI18n();
const KEY = 'META_ADS_COMMENTS_AI.CAMINHO.RESULT';
const format = value =>
  new Intl.NumberFormat(intlLocale(locale.value)).format(value);
const linhas = computed(() =>
  ['asked', 'tapped', 'received'].map(key => ({
    key,
    count: Number(props.path[key]) || 0,
    width: `${Math.max(4, Math.round(((Number(props.path[key]) || 0) / (Number(props.path.asked) || 1)) * 100))}%`,
  }))
);
const faltam = computed(
  () => (Number(props.path.tapped) || 0) - (Number(props.path.received) || 0)
);
const receberam = computed(() => Number(props.path.received) || 0);
const semNovos = computed(() =>
  receberam.value
    ? t(`${KEY}.NONE_NEW`, { count: format(receberam.value) }, receberam.value)
    : t(`${KEY}.NONE_YET`)
);
const novos = computed(() => Number(props.path.new_followers) || 0);
</script>

<template>
  <div data-ia-caminho-resultado class="flex flex-col gap-5">
    <div class="flex flex-col gap-1">
      <p
        class="m-0 text-2xl font-bold leading-tight tracking-tight text-n-slate-12 tabular-nums"
      >
        {{
          novos ? t(`${KEY}.NEW`, { count: format(novos) }, novos) : semNovos
        }}
      </p>
      <p v-if="novos" class="m-0 text-sm text-n-slate-11">
        {{ t(`${KEY}.NEW_HINT`) }}
      </p>
    </div>
    <ul class="m-0 flex list-none flex-col gap-3 p-0">
      <li
        v-for="linha in linhas"
        :key="linha.key"
        :data-ia-caminho-linha="linha.key"
        class="flex flex-col gap-1.5"
      >
        <span class="flex items-baseline justify-between gap-3 text-sm">
          <span class="text-n-slate-12">
            {{ t(`${KEY}.${linha.key.toUpperCase()}`) }}
          </span>
          <span class="text-base font-semibold text-n-slate-12 tabular-nums">
            {{ format(linha.count) }}
          </span>
        </span>
        <svg class="h-2.5 w-full rounded-full bg-n-alpha-2" aria-hidden="true">
          <rect
            :width="linha.width"
            height="100%"
            rx="5"
            :class="
              linha.key === 'received' ? 'fill-n-teal-9' : 'fill-n-blue-9'
            "
          />
        </svg>
      </li>
    </ul>
    <p
      v-if="faltam > 0"
      class="m-0 flex items-start gap-2 text-sm leading-6 text-n-slate-11"
    >
      <span class="i-lucide-clock mt-1 size-4 shrink-0" aria-hidden="true" />
      {{ t(`${KEY}.MISSING`, { count: format(faltam) }, faltam) }}
    </p>
    <p
      v-if="facebook"
      data-ia-caminho-resultado-facebook
      class="m-0 flex items-start gap-2 text-sm leading-6 text-n-slate-11"
    >
      <span class="i-lucide-info mt-1 size-4 shrink-0" aria-hidden="true" />
      {{ t(`${KEY}.FACEBOOK`, { count: format(facebook) }, facebook) }}
    </p>
  </div>
</template>
