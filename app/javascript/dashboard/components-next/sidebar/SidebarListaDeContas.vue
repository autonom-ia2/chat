<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMapGetter } from 'dashboard/composables/store';
import Icon from 'next/icon/Icon.vue';
import { DropdownSection, DropdownItem } from 'next/dropdown-menu/base';

// Lista "Alterar conta" (#3661): a mesma no nome da conta (topo do menu) e no menu da foto.
const { t } = useI18n();
const { accountId } = useAccount();
const currentUser = useMapGetter('getCurrentUser');

const contas = computed(() =>
  [...(currentUser.value.accounts || [])].sort((a, b) =>
    a.name.localeCompare(b.name)
  )
);

// Papel no idioma do painel (antes saía "administrator" cru, em inglês); função personalizada mostra o nome dela.
const funcaoDa = account =>
  account.custom_role_id
    ? account.custom_role.name
    : t(`AGENT_MGMT.AGENT_TYPES.${account.role.toUpperCase()}`);

const trocarDeConta = novoId => {
  window.location.href = `/app/accounts/${novoId}/dashboard`;
};
</script>

<template>
  <DropdownSection :title="t('SIDEBAR_ITEMS.SWITCH_ACCOUNT')">
    <DropdownItem
      v-for="account in contas"
      :id="`account-${account.id}`"
      :key="account.id"
      class="cursor-pointer min-h-11"
      :click="() => trocarDeConta(account.id)"
    >
      <template #label>
        <div
          :for="account.name"
          class="text-left rtl:text-right flex gap-2 items-center"
        >
          <span
            class="text-n-slate-12 max-w-36 truncate min-w-0"
            :title="account.name"
          >
            {{ account.name }}
          </span>
          <div class="flex-shrink-0 w-px h-3 bg-n-strong" />
          <span
            class="text-n-slate-11 max-w-24 truncate capitalize"
            :title="funcaoDa(account)"
          >
            {{ funcaoDa(account) }}
          </span>
        </div>
        <Icon
          v-show="account.id === accountId"
          icon="i-lucide-check"
          class="text-n-teal-11 size-5"
        />
      </template>
    </DropdownItem>
  </DropdownSection>
</template>
