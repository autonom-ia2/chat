<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import {
  logoDarkModeOf,
  LOGO_DARK_MODES,
} from '../../public_booking_v2/helpers/brand';

// A marca da corretora: a logo, ou a inicial na cor dela com o nome.
const props = defineProps({
  marca: { type: Object, required: true },
});

const { t } = useI18n();
const semLogo = ref(false);
const semLogoEscura = ref(false);

const logo = computed(() => (semLogo.value ? '' : props.marca.logo || ''));
const logoEscura = computed(() =>
  semLogoEscura.value ? '' : props.marca.logoEscura || ''
);
const modo = computed(() =>
  logoDarkModeOf({ darkUrl: logoEscura.value, source: props.marca.logoOrigem })
);
const inicial = computed(() => props.marca.nome.trim().charAt(0) || '?');
const IMAGEM = 'h-auto max-h-full w-auto max-w-[12rem] object-contain';
const CLARA = {
  [LOGO_DARK_MODES.OWN]: '[display:var(--bk-light-only,block)]',
  [LOGO_DARK_MODES.SAME]: 'block',
  [LOGO_DARK_MODES.PLATE]:
    'block rounded-lg bg-[var(--bk-plate)] p-[var(--bk-plate-pad)]',
};
</script>

<template>
  <header data-marca class="flex h-12 items-center gap-3">
    <template v-if="logo">
      <img
        :src="logo"
        :alt="t('MEUS_SEGUROS.LOGO', { nome: marca.nome })"
        :class="[IMAGEM, CLARA[modo]]"
        @error="semLogo = true"
      />
      <img
        v-if="logoEscura"
        :src="logoEscura"
        :alt="t('MEUS_SEGUROS.LOGO', { nome: marca.nome })"
        class="[display:var(--bk-dark-only,none)]"
        :class="IMAGEM"
        @error="semLogoEscura = true"
      />
    </template>
    <template v-else>
      <span
        aria-hidden="true"
        class="flex size-11 shrink-0 items-center justify-center rounded-xl bg-[var(--brand-fill)] text-xl font-bold uppercase text-[var(--brand-on)]"
      >
        {{ inicial }}
      </span>
      <span
        class="text-lg font-semibold leading-tight text-bk-strong [overflow-wrap:anywhere]"
      >
        {{ marca.nome }}
      </span>
    </template>
  </header>
</template>
