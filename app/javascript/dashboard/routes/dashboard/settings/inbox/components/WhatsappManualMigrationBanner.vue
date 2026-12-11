<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Banner from 'dashboard/components-next/banner/Banner.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';

const props = defineProps({
  // #3669 (A4): na tela nova do canal, o convite diz o porquê e o ganho, sem "aplicação compartilhada" nem "migração".
  telaNova: { type: Boolean, default: false },
});

const emit = defineEmits(['start']);
const { t } = useI18n();

const WHATSAPP_MANUAL_MIGRATION_GUIDE_URL = 'https://chwt.app/migrate-whatsapp';

const copyAntigo = computed(() => ({
  title: t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_MANUAL_MIGRATION.BANNER.TITLE'),
  description: t(
    'INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_MANUAL_MIGRATION.BANNER.DESCRIPTION'
  ),
  start: t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_MANUAL_MIGRATION.BANNER.START'),
  guide: t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_MANUAL_MIGRATION.BANNER.GUIDE'),
}));
const copy = computed(() =>
  props.telaNova
    ? {
        title: t('CANAIS_DE_ATENDIMENTO.CANAL.MIGRAR.TITULO'),
        description: t('CANAIS_DE_ATENDIMENTO.CANAL.MIGRAR.TEXTO'),
        start: t('CANAIS_DE_ATENDIMENTO.CANAL.MIGRAR.BOTAO'),
        // O guia de fora é em inglês e de outra marca: na tela nova, o botão já abre a troca.
        guide: '',
      }
    : copyAntigo.value
);
</script>

<template>
  <!-- #3669 (A4): na tela nova, um cartão como os outros da Visão geral: título, texto e o botão embaixo. -->
  <section
    v-if="telaNova"
    class="flex items-start gap-4 p-5 rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
    data-migrar
  >
    <span
      class="grid shrink-0 rounded-lg size-8 place-items-center bg-n-blue-3 text-n-blue-11"
      aria-hidden="true"
    >
      <span class="i-lucide-shield-check size-4" />
    </span>
    <div class="flex flex-col items-start gap-3">
      <div class="flex flex-col gap-0.5">
        <h3 class="m-0 text-base font-semibold text-n-slate-12">
          {{ copy.title }}
        </h3>
        <p class="m-0 text-sm text-n-slate-11">{{ copy.description }}</p>
      </div>
      <button
        type="button"
        class="inline-flex items-center gap-2 px-4 text-sm font-semibold transition min-h-11 rounded-xl bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
        @click="emit('start')"
      >
        {{ copy.start }}
      </button>
    </div>
  </section>
  <Banner
    v-else
    color="blue"
    :action-label="copy.start"
    @action="emit('start')"
  >
    <div class="flex items-start gap-2">
      <Icon
        icon="i-lucide-info"
        class="flex-shrink-0 mt-0.5 size-4 text-n-blue-11"
      />
      <div class="flex flex-col gap-0.5">
        <span class="font-medium text-n-blue-12">{{ copy.title }}</span>
        <span>
          {{ copy.description }}
          <a
            v-if="copy.guide"
            :href="WHATSAPP_MANUAL_MIGRATION_GUIDE_URL"
            target="_blank"
            rel="noopener noreferrer"
            class="underline link underline-offset-2"
          >
            {{ copy.guide }}
          </a>
        </span>
      </div>
    </div>
  </Banner>
</template>
