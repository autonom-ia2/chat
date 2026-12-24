<script>
import { defineAsyncComponent, ref, computed } from 'vue';

import NextSidebar from 'next/sidebar/Sidebar.vue';
import WootKeyShortcutModal from 'dashboard/components/widgets/modal/WootKeyShortcutModal.vue';
import AddAccountModal from 'dashboard/components/app/AddAccountModal.vue';
import UpgradePage from 'dashboard/routes/dashboard/upgrade/UpgradePage.vue';

import { useUISettings } from 'dashboard/composables/useUISettings';
import { useAccount } from 'dashboard/composables/useAccount';
import { useFusoAutomatico } from 'dashboard/composables/useFusoAutomatico';
import { useRingingCallsOnLoad } from 'dashboard/composables/useRingingCallsOnLoad';
import { useWindowSize } from '@vueuse/core';

import wootConstants from 'dashboard/constants/globals';
import { isUpgradePageBypassRoute } from 'dashboard/helper/routeHelpers';

const CommandBar = defineAsyncComponent(
  () => import('./commands/commandbar.vue')
);
const CommandBarV2 = defineAsyncComponent(
  () => import('dashboard/modules/command-bar/CommandBar.vue')
);

const LigacaoNaFrente = defineAsyncComponent(
  () => import('dashboard/components-next/call/LigacaoNaFrente.vue')
);

// #3890: o player de quem ouve uma ligação ao vivo segue a pessoa pelo painel.
const PlayerDaEscuta = defineAsyncComponent(
  () => import('dashboard/components-next/Calls/escuta/PlayerDaEscuta.vue')
);

const CrmFollowUpReminderModal = defineAsyncComponent(
  () => import('dashboard/components/crm/CrmFollowUpReminderModal.vue')
);

const EmailCampaignAiToast = defineAsyncComponent(
  () => import('dashboard/components/EmailCampaignAiToast.vue')
);

import CopilotContainer from 'dashboard/components/copilot/CopilotContainer.vue';

// V2.3 — "Copiloto Autonom.ia" widget (kanban + copilot gated; independent of Captain).
import AutonomiaCopilotContainer from 'dashboard/components/autonomia/copilot/AutonomiaCopilotContainer.vue';
import AutonomiaGuideLauncher from 'dashboard/components/autonomia/guide/AutonomiaGuideLauncher.vue';
import GuiaNaTela from 'dashboard/components/autonomia/guide/GuiaNaTela.vue';
import { guiaOcupaEspaco } from 'dashboard/composables/useEspacoDoGuia';
import { useTelaEmDia } from 'dashboard/components/autonomia/guide/useTelaEmDia';
import { useTemVoz } from 'dashboard/components/autonomia/guide/voz/useTemVoz';
// #4086: junto da página, e não à parte: sem a barra, o microfone ficaria ligado sem ter onde encerrar.
import VozNaTela from 'dashboard/components/autonomia/guide/voz/VozNaTela.vue';

import MobileSidebarLauncher from 'dashboard/components-next/sidebar/MobileSidebarLauncher.vue';
import { useTelaDeConversa } from 'dashboard/components-next/sidebar/useTelaDeConversa';
import { useCallsStore } from 'dashboard/stores/calls';
import { useLigacoesWahaStore } from 'dashboard/stores/ligacoesWaha';

export default {
  components: {
    NextSidebar,
    CommandBar,
    CommandBarV2,
    WootKeyShortcutModal,
    AddAccountModal,
    UpgradePage,
    CopilotContainer,
    AutonomiaCopilotContainer,
    AutonomiaGuideLauncher,
    GuiaNaTela,
    VozNaTela,
    LigacaoNaFrente,
    PlayerDaEscuta,
    CrmFollowUpReminderModal,
    EmailCampaignAiToast,
    MobileSidebarLauncher,
  },
  setup() {
    const upgradePageRef = ref(null);
    const { uiSettings, updateUISettings } = useUISettings();
    const { accountId } = useAccount();
    const { width: windowWidth } = useWindowSize();
    const callsStore = useCallsStore();
    const ligacoesWaha = useLigacoesWahaStore();
    useFusoAutomatico();
    // #2477: fora da conversa, abaixo de md, o botão flutuante do menu
    // (MobileSidebarLauncher, fixo em bottom-4 start-4, 56 px de altura) fica
    // por cima de toda tela. O layout reserva a faixa dele embaixo de uma vez:
    // o conteúdo de qualquer página termina acima do botão, sem classe por tela.
    // Barra fixa na base da tela fica fora do fluxo e não cabe nesta faixa: ela
    // começa depois do botão (ps-20), regra cobrada por barrasFixasDoCelular.spec.js.
    const telaDeConversa = useTelaDeConversa();
    useRingingCallsOnLoad();
    // O Guia mudou a conta: relê só o que mudou (#894, #4084).
    const { versaoDaTela } = useTelaEmDia();

    return {
      temVoz: useTemVoz(),
      guiaOcupaEspaco,
      uiSettings,
      updateUISettings,
      accountId,
      upgradePageRef,
      windowWidth,
      hasIncomingCall: computed(() => callsStore.hasIncomingCall),
      idsDasLigacoesWaha: computed(() => ligacoesWaha.ligacoes.map(l => l.id)),
      telaDeConversa,
      versaoDaTela,
    };
  },
  data() {
    return {
      showAccountModal: false,
      showCreateAccountModal: false,
      showShortcutModal: false,
      isMobileSidebarOpen: false,
    };
  },
  computed: {
    isSmallScreen() {
      return this.windowWidth < wootConstants.SMALL_SCREEN_BREAKPOINT;
    },
    showUpgradePage() {
      return this.upgradePageRef?.shouldShowUpgradePage;
    },
    isAccountPaywalled() {
      return this.upgradePageRef?.isAccountPaywalled;
    },
    hasCommandBarV2() {
      // Fork (upgrade 4.20.1, #3120): the new command bar (jumpbar, #16503) stays off,
      // because ⌘K focuses the conversation list search (#2211).
      return false;
    },
    bypassUpgradePage() {
      return isUpgradePageBypassRoute(this.$route.name);
    },
    previouslyUsedDisplayType() {
      const {
        previously_used_conversation_display_type: conversationDisplayType,
      } = this.uiSettings;
      return conversationDisplayType;
    },
  },
  watch: {
    // #3856: chegou ligação, a gaveta do menu fecha. Com ela aberta, o aria-modal dela esconderia o cartão da ligação
    // do leitor de tela, e o cartão que vai para dentro da conversa aberta ficaria na camada inert.
    hasIncomingCall(chegou) {
      if (chegou) this.closeMobileSidebar();
    },
    // A ligação nova, não a contagem: uma que termina e outra que chega na mesma rodada não mudam o total.
    idsDasLigacoesWaha(agora, antes) {
      if (agora.some(id => !antes.includes(id))) this.closeMobileSidebar();
    },
    isSmallScreen: {
      handler() {
        // #3856: girar o celular ou alargar a janela fecha a gaveta; ao voltar, o menu não reaparece aberto sozinho.
        if (!this.isSmallScreen) this.closeMobileSidebar();
        const { LAYOUT_TYPES } = wootConstants;
        if (window.innerWidth <= wootConstants.SMALL_SCREEN_BREAKPOINT) {
          this.updateUISettings({
            conversation_display_type: LAYOUT_TYPES.EXPANDED,
          });
        } else {
          this.updateUISettings({
            conversation_display_type: this.previouslyUsedDisplayType,
          });
        }
      },
      immediate: true,
    },
  },
  methods: {
    toggleMobileSidebar() {
      this.isMobileSidebarOpen = !this.isMobileSidebarOpen;
    },
    closeMobileSidebar() {
      this.isMobileSidebarOpen = false;
    },
    openCreateAccountModal() {
      this.showAccountModal = false;
      this.showCreateAccountModal = true;
    },
    closeCreateAccountModal() {
      this.showCreateAccountModal = false;
    },
    toggleAccountModal() {
      this.showAccountModal = !this.showAccountModal;
    },
    toggleKeyShortcutModal() {
      this.showShortcutModal = true;
    },
    closeKeyShortcutModal() {
      this.showShortcutModal = false;
    },
  },
};
</script>

<template>
  <div class="flex flex-col flex-grow overflow-hidden text-n-slate-12">
    <div class="flex flex-1 min-h-0 max-md:flex-col">
      <!-- #4084: a página. Com o Guia na tela, o que ela prende na janela (`fixed`: gavetas, janelas, barras, o botão do
        menu) passa a se prender a esta área e termina onde o Guia começa, sem regra em cada tela. -->
      <div
        data-pagina
        class="flex flex-1 min-w-0 min-h-0 overflow-hidden"
        :class="{ '[contain:layout]': guiaOcupaEspaco }"
      >
        <NextSidebar
          :is-mobile-sidebar-open="isMobileSidebarOpen"
          @toggle-account-modal="toggleAccountModal"
          @open-key-shortcut-modal="toggleKeyShortcutModal"
          @close-key-shortcut-modal="closeKeyShortcutModal"
          @show-create-account-modal="openCreateAccountModal"
          @close-mobile-sidebar="closeMobileSidebar"
        />

        <main
          class="flex flex-1 h-full w-full min-h-0 px-0 overflow-hidden bg-n-surface-1"
          :class="{ 'max-md:pb-20': !telaDeConversa }"
        >
          <!-- #3856: a página. Com a gaveta do menu aberta no celular, o Sidebar.vue deixa esta camada `inert`
            (useFundoInerte.js); `contents` não muda o layout. Ligação, lembrete e as janelas que a própria gaveta abre
            (criar conta, atalhos, aparência) ficam de fora, e a gaveta fecha quando elas abrem ou quando chega ligação:
            o aria-modal dela as esconderia do leitor de tela. -->
          <div data-fundo-da-gaveta class="contents">
            <UpgradePage
              v-show="showUpgradePage"
              ref="upgradePageRef"
              :bypass-upgrade-page="bypassUpgradePage"
            >
              <MobileSidebarLauncher
                :is-mobile-sidebar-open="isMobileSidebarOpen"
                @toggle="toggleMobileSidebar"
              />
            </UpgradePage>
            <template v-if="!showUpgradePage">
              <router-view :key="versaoDaTela" />
              <AutonomiaGuideLauncher />
              <MobileSidebarLauncher
                :is-mobile-sidebar-open="isMobileSidebarOpen"
                @toggle="toggleMobileSidebar"
              />
              <CopilotContainer />
              <AutonomiaCopilotContainer />
            </template>
          </div>
          <EmailCampaignAiToast v-if="!showUpgradePage" />
          <AddAccountModal
            :show="showCreateAccountModal"
            @close-account-create-modal="closeCreateAccountModal"
          />
          <WootKeyShortcutModal
            v-model:show="showShortcutModal"
            @close="closeKeyShortcutModal"
            @clickaway="closeKeyShortcutModal"
          />
        </main>
      </div>
      <GuiaNaTela v-if="!showUpgradePage" />
    </div>
    <!-- #4084: a busca (⌘K), a ligação, a escuta e o lembrete ficam fora da página: dentro dela, com o Guia na tela, uma
      gaveta os cobriria. Todos terminam onde o Guia começa, por `--guia-ao-lado` e `--guia-embaixo`; a busca, que é
      `fixed` por dentro, pela moldura dela. -->
    <div
      data-moldura-da-busca
      class="fixed inset-0 end-[var(--guia-ao-lado,0px)] bottom-[var(--guia-embaixo,0px)] z-[9999] [contain:layout] pointer-events-none [&>*]:pointer-events-auto"
    >
      <CommandBarV2 v-if="hasCommandBarV2" :is-paywalled="isAccountPaywalled" />
      <CommandBar v-else :is-paywalled="isAccountPaywalled" />
    </div>
    <template v-if="!showUpgradePage">
      <LigacaoNaFrente />
      <PlayerDaEscuta />
      <CrmFollowUpReminderModal />
      <VozNaTela v-if="temVoz" />
    </template>
  </div>
</template>
