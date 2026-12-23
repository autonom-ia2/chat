<script setup>
import { computed } from 'vue';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMapGetter } from 'dashboard/composables/store';
import { useBrandedSidebar } from 'dashboard/composables/useBrandedSidebar';
import { useI18n } from 'vue-i18n';
import ButtonNext from 'next/button/Button.vue';
import Logo from 'next/icon/Logo.vue';
import SidebarListaDeContas from './SidebarListaDeContas.vue';

import {
  DropdownContainer,
  DropdownBody,
  DropdownItem,
} from 'next/dropdown-menu/base';

defineProps({
  isCollapsed: {
    type: Boolean,
    default: false,
  },
  // Menu novo (#3661): símbolo e nome na mesma linha, com espaço para o Recolher à direita.
  emLinha: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits(['showCreateAccountModal']);

const { t } = useI18n();
const { accountId, currentAccount } = useAccount();
const globalConfig = useMapGetter('globalConfig/get');

const userAccounts = useMapGetter('getUserAccounts');

const showAccountSwitcher = computed(
  () => userAccounts.value.length > 1 && currentAccount.value.name
);

// Cor de marca efetiva (vazia no tema escuro). Ver dashboard/composables/useBrandedSidebar.
const { brandedColor: sidebarBackgroundColor } = useBrandedSidebar();

const sidebarDropdownStyle = computed(() =>
  sidebarBackgroundColor.value
    ? { '--sidebar-background-color': sidebarBackgroundColor.value }
    : {}
);

const emitNewAccount = () => {
  emit('showCreateAccountModal');
};
</script>

<template>
  <DropdownContainer>
    <template #trigger="{ toggle, isOpen }">
      <!-- Collapsed view: Logo trigger -->
      <button
        v-if="isCollapsed"
        class="grid flex-shrink-0 place-content-center p-2 rounded-lg cursor-pointer hover:bg-n-alpha-1"
        :class="{ 'bg-n-alpha-1': isOpen }"
        :title="currentAccount.name"
        @click="toggle"
      >
        <Logo class="size-9 object-contain" />
      </button>
      <!-- Expanded view: logo is branding; only the account row opens the switcher. -->
      <div
        v-else
        class="flex w-full min-w-0"
        :class="
          emLinha
            ? 'flex-row items-center gap-2'
            : 'flex-col items-center gap-1.5 text-center'
        "
      >
        <Logo
          :class="
            emLinha
              ? 'size-8 flex-shrink-0 object-contain'
              : 'h-14 w-full max-w-[10rem] object-contain'
          "
        />
        <button
          id="sidebar-account-switcher"
          :data-account-id="accountId"
          aria-haspopup="listbox"
          aria-controls="account-options"
          :title="currentAccount.name"
          class="flex w-full min-w-0 items-center gap-1 rounded-lg px-2"
          :class="[
            emLinha
              ? 'h-11 justify-start text-start'
              : 'h-7 justify-center text-center',
            isOpen && 'bg-n-alpha-1',
            showAccountSwitcher
              ? 'hover:bg-n-alpha-1 cursor-pointer'
              : 'cursor-default',
          ]"
          @click="() => showAccountSwitcher && toggle()"
        >
          <span
            class="min-w-0 truncate font-medium text-n-slate-12"
            :class="emLinha ? 'text-base leading-6' : 'text-sm leading-5'"
            aria-live="polite"
          >
            {{ currentAccount.name }}
          </span>

          <span
            v-if="showAccountSwitcher"
            aria-hidden="true"
            class="i-lucide-chevron-down size-4 flex-shrink-0 text-n-slate-10"
          />
        </button>
      </div>
    </template>
    <DropdownBody
      v-if="showAccountSwitcher || isCollapsed"
      class="min-w-80 z-50"
      :class="{ 'sidebar-branded-dropdown': sidebarBackgroundColor }"
      :style="sidebarDropdownStyle"
      :solid-surface="Boolean(sidebarBackgroundColor)"
      :solid-background-color="sidebarBackgroundColor"
    >
      <SidebarListaDeContas />
      <DropdownItem v-if="globalConfig.createNewAccountFromDashboard">
        <ButtonNext
          color="slate"
          variant="faded"
          class="w-full"
          size="sm"
          @click="emitNewAccount"
        >
          {{ t('CREATE_ACCOUNT.NEW_ACCOUNT') }}
        </ButtonNext>
      </DropdownItem>
    </DropdownBody>
  </DropdownContainer>
</template>
