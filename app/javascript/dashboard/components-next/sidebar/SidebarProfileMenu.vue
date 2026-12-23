<script setup>
import { computed, nextTick, onMounted, ref, watch } from 'vue';
import Auth from 'dashboard/api/auth';
import InviteConnectionAPI from 'dashboard/api/autonomia/inviteConnection';
import { useMapGetter } from 'dashboard/composables/store';
import { useBrandedSidebar } from 'dashboard/composables/useBrandedSidebar';
import { useI18n } from 'vue-i18n';
import Avatar from 'next/avatar/Avatar.vue';
import SidebarProfileMenuStatus from './SidebarProfileMenuStatus.vue';
import SidebarListaDeContas from './SidebarListaDeContas.vue';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { isVoiceCallEnabled } from 'dashboard/helper/inbox';

import {
  DropdownContainer,
  DropdownBody,
  DropdownSeparator,
  DropdownItem,
} from 'next/dropdown-menu/base';
import CustomBrandPolicyWrapper from '../../components/CustomBrandPolicyWrapper.vue';
import { openCommandBar } from 'dashboard/modules/command-bar/openCommandBar';

defineProps({
  isCollapsed: { type: Boolean, default: false },
  // Menu novo (#4067): 44 px de altura e o nome no mesmo começo de texto dos itens acima.
  menuNovo: { type: Boolean, default: false },
});

// `abriuFora`: o item abre algo fora do menu (suporte, aparência); no celular a gaveta fecha antes (#3856).
const emit = defineEmits(['close', 'openKeyShortcutModal', 'abriuFora']);

defineOptions({
  inheritAttrs: false,
});

const { t } = useI18n();

const currentUser = useMapGetter('getCurrentUser');
const currentUserAvailability = useMapGetter('getCurrentUserAvailability');
const inboxes = useMapGetter('inboxes/getInboxes');
const accountId = useMapGetter('getCurrentAccountId');
const globalConfig = useMapGetter('globalConfig/get');
const isFeatureEnabledonAccount = useMapGetter(
  'accounts/isFeatureEnabledonAccount'
);
const inviteConnectionAvailable = ref(false);

// "Alterar conta" (#3661): quem tem mais de uma conta troca por aqui também, com o menu recolhido (o símbolo do
// topo passou a abrir o menu). A lista abre dentro deste mesmo menu, com Voltar.
const { currentAccount } = useAccount();
const userAccounts = useMapGetter('getUserAccounts');
const temVariasContas = computed(() => userAccounts.value.length > 1);
const vendoContas = ref(false);
// A vista troca inteira (v-if), então o foco do teclado vai para o primeiro item da vista nova.
const verContas = async valor => {
  vendoContas.value = valor;
  await nextTick();
  document
    .querySelector(
      valor ? '[data-voltar-do-alterar-conta]' : '[data-alterar-conta]'
    )
    ?.focus();
};
const fechar = () => {
  vendoContas.value = false;
  emit('close');
};

const fetchInviteConnection = async () => {
  if (!accountId.value) return;

  try {
    const { data } = await InviteConnectionAPI.show();
    inviteConnectionAvailable.value = !!data.inbox;
  } catch {
    inviteConnectionAvailable.value = false;
  }
};

onMounted(fetchInviteConnection);
watch(accountId, fetchInviteConnection);

const hasVoiceInbox = computed(() => inboxes.value.some(isVoiceCallEnabled));
// Fork (upgrade 4.20.1, #3120): the work preferences (accept conversations / calls, #16342) stay
// hidden, so the status menu matches the fork and nobody turns off conversation assignment.
const showWorkPreferences = false;

const showChatSupport = computed(() => {
  return (
    isFeatureEnabledonAccount.value(
      accountId.value,
      FEATURE_FLAGS.CONTACT_CHATWOOT_SUPPORT_TEAM
    ) && globalConfig.value.chatwootInboxToken
  );
});

const toggleChatSupport = () => {
  if (window.$chatwoot) {
    window.$chatwoot.toggle();
  }
};

const menuItems = computed(() => {
  return [
    {
      show: showChatSupport.value,
      showOnCustomBrandedInstance: false,
      label: t('SIDEBAR_ITEMS.CONTACT_SUPPORT'),
      icon: 'i-lucide-life-buoy',
      click: () => {
        emit('abriuFora');
        toggleChatSupport();
      },
    },
    {
      show: true,
      showOnCustomBrandedInstance: true,
      label: t('SIDEBAR_ITEMS.KEYBOARD_SHORTCUTS'),
      icon: 'i-lucide-keyboard',
      click: () => {
        emit('openKeyShortcutModal');
      },
    },
    {
      show: inviteConnectionAvailable.value,
      showOnCustomBrandedInstance: true,
      label: t('SIDEBAR_ITEMS.INVITE_CONNECTION'),
      icon: 'i-lucide-qr-code',
      link: {
        name: 'autonomia_invite_connection',
        params: { accountId: accountId.value },
      },
    },
    {
      show: true,
      showOnCustomBrandedInstance: true,
      label: t('SIDEBAR_ITEMS.PROFILE_SETTINGS'),
      icon: 'i-lucide-user-pen',
      link: { name: 'profile_settings_index' },
    },
    {
      show: true,
      showOnCustomBrandedInstance: true,
      label: t('SIDEBAR_ITEMS.APPEARANCE'),
      icon: 'i-lucide-palette',
      click: () => {
        emit('abriuFora');
        openCommandBar({ page: 'appearance_settings' });
      },
    },
    {
      show: true,
      showOnCustomBrandedInstance: true,
      label: t('SIDEBAR_ITEMS.DOCS'),
      icon: 'i-lucide-library-big',
      link: { name: 'central_de_ajuda' },
    },
    {
      show: true,
      showOnCustomBrandedInstance: false,
      label: t('SIDEBAR_ITEMS.CHANGELOG'),
      icon: 'i-lucide-scroll-text',
      link: 'https://www.chatwoot.com/changelog/',
      nativeLink: true,
      target: '_blank',
    },
    {
      show: currentUser.value.type === 'SuperAdmin',
      showOnCustomBrandedInstance: true,
      label: t('SIDEBAR_ITEMS.SUPER_ADMIN_CONSOLE'),
      icon: 'i-lucide-castle',
      link: '/super_admin',
      nativeLink: true,
      target: '_blank',
    },
    {
      show: true,
      showOnCustomBrandedInstance: true,
      label: t('SIDEBAR_ITEMS.LOGOUT'),
      icon: 'i-lucide-power',
      click: Auth.logout,
    },
  ];
});

const allowedMenuItems = computed(() => {
  return menuItems.value.filter(item => item.show);
});

// Cor de marca efetiva (vazia no tema escuro). Ver dashboard/composables/useBrandedSidebar.
const { brandedColor: sidebarBackgroundColor } = useBrandedSidebar();

const sidebarDropdownStyle = computed(() =>
  sidebarBackgroundColor.value
    ? { '--sidebar-background-color': sidebarBackgroundColor.value }
    : {}
);
</script>

<template>
  <DropdownContainer
    class="relative min-w-0"
    :class="isCollapsed ? 'w-auto' : 'w-full'"
    @close="fechar"
  >
    <template #trigger="{ toggle, isOpen }">
      <button
        data-menu-da-foto
        class="flex items-center p-1 text-left rounded-lg cursor-pointer hover:bg-n-alpha-1"
        :class="[
          { 'bg-n-alpha-1': isOpen },
          isCollapsed ? 'justify-center' : 'w-full',
          menuNovo ? 'gap-3 min-h-11 min-w-11' : 'gap-2',
        ]"
        :title="isCollapsed ? currentUser.available_name : undefined"
        @click="toggle"
      >
        <Avatar
          :size="32"
          :name="currentUser.available_name"
          :src="currentUser.avatar_url"
          :status="currentUserAvailability"
          class="flex-shrink-0"
        />
        <div v-if="!isCollapsed" class="min-w-0">
          <div class="text-sm font-medium leading-4 truncate text-n-slate-12">
            {{ currentUser.available_name }}
          </div>
          <div class="text-xs truncate text-n-slate-11">
            {{ currentUser.email }}
          </div>
        </div>
      </button>
    </template>
    <DropdownBody
      class="bottom-12 z-50 mb-2 w-80 ltr:left-0 rtl:right-0"
      :class="{ 'sidebar-branded-dropdown': sidebarBackgroundColor }"
      :style="sidebarDropdownStyle"
      :solid-surface="Boolean(sidebarBackgroundColor)"
      :solid-background-color="sidebarBackgroundColor"
    >
      <template v-if="vendoContas">
        <DropdownItem
          data-voltar-do-alterar-conta
          :label="t('FORK_SIDEBAR.VOLTAR')"
          icon="i-lucide-chevron-left"
          preserve-open
          :click="() => verContas(false)"
        />
        <DropdownSeparator />
        <SidebarListaDeContas />
      </template>
      <template v-else>
        <SidebarProfileMenuStatus
          :has-voice-inbox="showWorkPreferences && hasVoiceInbox"
        />
        <DropdownSeparator />
        <DropdownItem
          v-if="temVariasContas"
          data-alterar-conta
          icon="i-lucide-arrow-left-right"
          preserve-open
          :click="() => verContas(true)"
        >
          <template #label>
            <span class="flex-1 min-w-0">{{
              t('SIDEBAR_ITEMS.SWITCH_ACCOUNT')
            }}</span>
            <span class="max-w-32 truncate text-n-slate-11">
              {{ currentAccount.name }}
            </span>
            <span
              class="i-lucide-chevron-right size-4 flex-shrink-0 text-n-slate-11"
              aria-hidden="true"
            />
          </template>
        </DropdownItem>
        <template v-for="item in allowedMenuItems" :key="item.label">
          <CustomBrandPolicyWrapper
            :show-on-custom-branded-instance="item.showOnCustomBrandedInstance"
          >
            <DropdownItem v-if="item.show" v-bind="item" />
          </CustomBrandPolicyWrapper>
        </template>
      </template>
    </DropdownBody>
  </DropdownContainer>
</template>
