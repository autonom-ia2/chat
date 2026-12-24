<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import ButtonGroup from 'dashboard/components-next/buttonGroup/ButtonGroup.vue';
import { useEscondeAoRolar } from './useEscondeAoRolar';
import { useTelaDeConversa } from './useTelaDeConversa';
import SinalDoWhatsapp from './fork/SinalDoWhatsapp.vue';
import { useWhatsappCaido } from 'dashboard/components-next/conversa-canal/faixa-whatsapp/useWhatsappCaido';
import { useStore } from 'vuex';
import { useRoute } from 'vue-router';
import { pilulaDaCotacao, TOM } from './fork/pilulaDaCotacao';
import { MENU_DO_CELULAR } from 'dashboard/helper/destaqueDoGuia';

const props = defineProps({
  isMobileSidebarOpen: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits(['toggle']);

const isConversationRoute = useTelaDeConversa();

// #2207 — some enquanto a página rola; com o menu aberto, fica. Só existe abaixo de md (md:hidden).
const launcher = ref(null);
const { rolando } = useEscondeAoRolar(launcher);
const escondido = computed(() => rolando.value && !props.isMobileSidebarOpen);

// #3326: com o menu fechado, o sinal de WhatsApp desconectado fica neste botão.
const { t } = useI18n();
const { temCaixaFora, rotulos } = useWhatsappCaido();
// #3719 PR 4: no último dia grátis e na pausa do Agente de Cotação, quem administra vê o ponto âmbar aqui também,
// com o menu fechado (a pílula do item Cotação fica dentro do menu). A situação vem da conta (pilulaDaCotacao.js).
const store = useStore();
const route = useRoute();
const avisoDaCotacao = computed(() => {
  if (store.getters.getCurrentRole !== 'administrator') return null;
  const conta = store.getters['accounts/getAccount']?.(
    Number(route.params?.accountId)
  );
  const pilula = pilulaDaCotacao(conta?.autonomia_insurance_menu, t);
  return pilula?.tom === TOM.AMBAR ? pilula : null;
});
const nomeDoBotao = computed(() => {
  const base = temCaixaFora.value
    ? // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      t(rotulos.value.botao)
    : t('CONVERSA_CANAL.WHATSAPP_CAIU.ABRIR_MENU');
  if (!avisoDaCotacao.value) return base;
  return t('FORK_SIDEBAR.COTACAO.NO_BOTAO_DO_MENU', {
    menu: base,
    aviso: avisoDaCotacao.value.texto,
  });
});

const toggleSidebar = () => {
  emit('toggle');
};
</script>

<template>
  <div
    v-if="!isConversationRoute"
    id="mobile-sidebar-launcher"
    ref="launcher"
    class="fixed bottom-4 ltr:left-4 rtl:right-4 z-40 transition duration-200 ease-out motion-reduce:transition-none block md:hidden focus-within:opacity-100 focus-within:translate-y-0 focus-within:pointer-events-auto"
    :class="[
      {
        'ltr:translate-x-48 rtl:-translate-x-48': isMobileSidebarOpen,
        'opacity-0 translate-y-4 pointer-events-none': escondido,
      },
    ]"
  >
    <ButtonGroup
      class="rounded-full bg-n-alpha-2 backdrop-blur-lg p-1 shadow hover:shadow-md"
    >
      <Button
        icon="i-lucide-menu"
        no-animation
        class="!rounded-full !bg-n-solid-3 dark:!bg-n-alpha-2 !text-n-slate-12 text-xl transition-all duration-200 ease-out hover:brightness-110"
        lg
        :aria-label="nomeDoBotao"
        :data-guia-abre="MENU_DO_CELULAR"
        @click="toggleSidebar"
      />
    </ButtonGroup>
    <SinalDoWhatsapp
      v-if="!isMobileSidebarOpen"
      ponto
      class="!top-0 !end-0 !size-5"
    />
    <span
      v-if="avisoDaCotacao && !isMobileSidebarOpen"
      data-ponto-da-cotacao
      aria-hidden="true"
      class="absolute top-0 size-3.5 rounded-full bg-n-amber-9 ring-2 ring-n-background"
      :class="temCaixaFora ? 'start-0' : 'end-0'"
    />
  </div>
  <template v-else />
</template>
