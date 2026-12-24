<script setup>
import Button from 'dashboard/components-next/button/Button.vue';
import ButtonGroup from 'dashboard/components-next/buttonGroup/ButtonGroup.vue';
import CopilotNudge from 'dashboard/components-next/copilot/CopilotNudge.vue';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { usePainelDoGuia } from 'dashboard/composables/usePainelDoGuia';
import {
  useCopilotDot,
  COPILOT_OPEN_SOURCES,
} from 'dashboard/composables/useCopilotDot';
import { computed, watch } from 'vue';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { useMapGetter } from 'dashboard/composables/store';
import { useKeyboardEvents } from 'dashboard/composables/useKeyboardEvents';

const { updateUISettings } = useUISettings();
const { fechar: fecharGuia } = usePainelDoGuia();

const currentAccountId = useMapGetter('getCurrentAccountId');
const isFeatureEnabledonAccount = useMapGetter(
  'accounts/isFeatureEnabledonAccount'
);

const showCopilotTab = computed(() =>
  isFeatureEnabledonAccount.value(currentAccountId.value, FEATURE_FLAGS.CAPTAIN)
);

const { uiSettings } = useUISettings();
const { showDot, trackDotShown, openCopilot } = useCopilotDot();
const isContactSidebarOpen = computed(
  () => uiSettings.value.is_contact_sidebar_open
);
const isCopilotPanelOpen = computed(
  () => uiSettings.value.is_copilot_panel_open
);

// Copiloto Autonom.ia — vive DENTRO da conversa (não é botão flutuante). Gated pelas flags do CRM
// (independe do Captain). Mutuamente exclusivo com o painel de contato e com o copiloto nativo.
const globalConfig = useMapGetter('globalConfig/get');
const showAutonomiaCopilot = computed(
  () =>
    globalConfig.value?.crmKanbanEnabled === true &&
    globalConfig.value?.crmCopilotEnabled === true
);
const isAutonomiaCopilotOpen = computed(
  () => uiSettings.value.is_autonomia_copilot_panel_open
);

const handleConversationSidebarToggle = () => {
  updateUISettings({
    is_contact_sidebar_open: !isContactSidebarOpen.value,
    is_copilot_panel_open: false,
    is_autonomia_copilot_panel_open: false,
  });
};

const handleCopilotSidebarToggle = () => {
  if (!isCopilotPanelOpen.value) {
    openCopilot(COPILOT_OPEN_SOURCES.SIDEBAR_TAB);
    return;
  }

  updateUISettings({
    is_contact_sidebar_open: false,
    is_copilot_panel_open: false,
    is_autonomia_copilot_panel_open: false,
  });
};

// #3191 — abrir o copiloto fecha o Guia: os dois têm a mesma largura e não cabem juntos ao lado
// da conversa (o Guia, ao abrir, fecha o copiloto).
const handleAutonomiaCopilotToggle = () => {
  updateUISettings({
    is_contact_sidebar_open: false,
    is_copilot_panel_open: false,
    is_autonomia_copilot_panel_open: true,
  });
  fecharGuia();
};

const showCopilotDot = computed(
  () =>
    showCopilotTab.value &&
    !showAutonomiaCopilot.value &&
    showDot.value &&
    !isCopilotPanelOpen.value
);
watch(
  showCopilotDot,
  isDotVisible => {
    if (isDotVisible) trackDotShown(COPILOT_OPEN_SOURCES.SIDEBAR_TAB);
  },
  { immediate: true }
);

const keyboardEvents = {
  'Alt+KeyO': {
    action: handleConversationSidebarToggle,
  },
};
useKeyboardEvents(keyboardEvents);
</script>

<template>
  <ButtonGroup
    class="flex flex-col justify-center items-center absolute top-36 xl:top-24 ltr:right-2 rtl:left-2 bg-n-solid-2/90 backdrop-blur-lg border border-n-weak/50 rounded-full gap-1.5 p-1.5 shadow-sm transition-shadow duration-200 hover:shadow !z-20"
  >
    <Button
      v-tooltip.top="$t('CONVERSATION.SIDEBAR.CONTACT')"
      ghost
      slate
      sm
      class="!rounded-full transition-all duration-[250ms] ease-out active:!scale-95 active:!brightness-105 active:duration-75"
      :class="{
        'bg-n-alpha-2 active:shadow-sm': isContactSidebarOpen,
      }"
      icon="i-ph-user-bold"
      @click="handleConversationSidebarToggle"
    />
    <CopilotNudge
      v-if="showCopilotTab && !showAutonomiaCopilot"
      :show="showCopilotDot"
    >
      <Button
        v-tooltip.bottom="$t('CONVERSATION.SIDEBAR.COPILOT')"
        ghost
        slate
        sm
        class="!rounded-full transition-all duration-[250ms] ease-out active:!scale-95 active:duration-75"
        :class="{
          'bg-n-alpha-2 !text-n-iris-9 active:!brightness-105 active:shadow-sm':
            isCopilotPanelOpen,
        }"
        icon="i-woot-captain"
        @click="handleCopilotSidebarToggle"
      />
    </CopilotNudge>
    <Button
      v-if="showAutonomiaCopilot"
      v-tooltip.bottom="$t('AUTONOMIA_COPILOT.TITLE')"
      ghost
      slate
      sm
      class="!rounded-full transition-all duration-[250ms] ease-out active:!scale-95 active:duration-75"
      :class="{
        'bg-n-alpha-2 !text-n-iris-9 active:!brightness-105 active:shadow-sm':
          isAutonomiaCopilotOpen,
      }"
      icon="i-lucide-sparkles"
      @click="handleAutonomiaCopilotToggle"
    />
  </ButtonGroup>
</template>
