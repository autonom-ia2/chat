<script setup>
import { computed, useSlots, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { nomeDoContatoNaTela } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import { vOnClickOutside } from '@vueuse/components';
import { useEventListener } from '@vueuse/core';

import Button from 'dashboard/components-next/button/Button.vue';
import Breadcrumb from 'dashboard/components-next/breadcrumb/Breadcrumb.vue';
import ComposeConversation from 'dashboard/components-next/NovaConversa/NovaConversaEntrada.vue';
import VoiceCallButton from 'dashboard/components-next/Contacts/VoiceCallButton.vue';

const props = defineProps({
  relationshipsLayout: { type: Boolean, default: false },
  selectedContact: {
    type: Object,
    default: () => ({}),
  },
  isUpdating: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits(['goToContactsList', 'toggleBlock']);

const { t } = useI18n();
const slots = useSlots();
const route = useRoute();

const isContactSidebarOpen = ref(false);

const contactId = computed(() => route.params.contactId);

// Nome que é só telefone sai legível na trilha (#2255); só exibição.
const selectedContactName = computed(() =>
  nomeDoContatoNaTela(props.selectedContact)
);

const breadcrumbItems = computed(() => {
  const items = [
    {
      label: t('CONTACTS_LAYOUT.HEADER.BREADCRUMB.CONTACTS'),
      link: '#',
    },
  ];
  if (props.selectedContact) {
    items.push({
      label: selectedContactName.value,
    });
  }
  return items;
});

const isContactBlocked = computed(() => {
  return props.selectedContact?.blocked;
});

const handleBreadcrumbClick = () => {
  emit('goToContactsList');
};

const toggleBlock = () => {
  emit('toggleBlock', isContactBlocked.value);
};

const handleConversationSidebarToggle = () => {
  isContactSidebarOpen.value = !isContactSidebarOpen.value;
};

const closeMobileSidebar = () => {
  if (!isContactSidebarOpen.value) return;
  isContactSidebarOpen.value = false;
};
useEventListener(
  window,
  'keydown',
  event => {
    if (event.key !== 'Escape' || event.defaultPrevented) return;
    const openChoice = event.target?.closest?.(
      '[role="combobox"][aria-expanded="true"]'
    );
    if (openChoice) return;
    if (
      document.querySelector(
        '[data-popover-content], dialog[open], [data-nova-conversa-gaveta]'
      )
    )
      return;
    closeMobileSidebar();
  },
  { capture: true }
);
</script>

<template>
  <section
    class="flex w-full h-full overflow-hidden justify-evenly bg-n-surface-1"
  >
    <div
      class="flex min-w-0 flex-col w-full h-full transition-all duration-300"
      :class="relationshipsLayout ? '' : 'ltr:2xl:ml-56 rtl:2xl:mr-56'"
    >
      <header class="sticky top-0 z-10 px-6 3xl:px-0">
        <div class="w-full mx-auto max-w-[40.625rem]">
          <div
            class="flex flex-col xs:flex-row items-start xs:items-center justify-between w-full py-7 gap-2"
          >
            <slot name="breadcrumb">
              <Breadcrumb
                :items="breadcrumbItems"
                @click="handleBreadcrumbClick"
              />
            </slot>
            <div
              v-if="!relationshipsLayout"
              class="flex flex-wrap items-center gap-2"
            >
              <Button
                :label="
                  !isContactBlocked
                    ? $t('CONTACTS_LAYOUT.HEADER.BLOCK_CONTACT')
                    : $t('CONTACTS_LAYOUT.HEADER.UNBLOCK_CONTACT')
                "
                size="sm"
                slate
                :is-loading="isUpdating"
                :disabled="isUpdating"
                @click="toggleBlock"
              />
              <VoiceCallButton
                :phone="selectedContact?.phoneNumber"
                :contact-id="contactId"
                :label="$t('CONTACT_PANEL.CALL')"
                size="sm"
              />
              <ComposeConversation :contact-id="contactId">
                <template #trigger>
                  <Button
                    :label="$t('CONTACTS_LAYOUT.HEADER.SEND_MESSAGE')"
                    size="sm"
                  />
                </template>
              </ComposeConversation>
            </div>
          </div>
        </div>
      </header>
      <main class="flex-1 px-6 overflow-y-auto 3xl:px-px">
        <div class="w-full py-4 mx-auto max-w-[40.625rem]">
          <slot name="default" />
        </div>
      </main>
    </div>

    <!-- Desktop sidebar -->
    <div
      v-if="slots.sidebar"
      class="hidden shrink-0 flex-col border-s border-n-weak bg-n-solid-2"
      :class="
        relationshipsLayout
          ? 'xl:flex w-[37rem]'
          : 'lg:flex min-w-52 w-full max-w-md'
      "
    >
      <div class="shrink-0">
        <slot name="sidebarHeader" context="desktop" />
      </div>
      <div class="flex-1 min-h-0 overflow-y-auto pb-6 pt-3">
        <slot name="sidebar" context="desktop" />
      </div>
    </div>

    <!-- Mobile sidebar container -->
    <div
      v-if="slots.sidebar"
      class="fixed top-0 ltr:right-0 rtl:left-0 h-full z-50 flex justify-end duration-200 ease-in-out"
      :class="[
        relationshipsLayout ? 'xl:hidden' : 'lg:hidden',
        relationshipsLayout ? 'transition-none' : 'transition-all',
        isContactSidebarOpen ? 'w-full' : 'w-16',
      ]"
    >
      <!-- Toggle button -->
      <div
        v-on-click-outside="[
          closeMobileSidebar,
          {
            ignore: [
              '#contact-sidebar-content',
              'dialog.ProseMirror-prompt-backdrop',
              '[data-popover-content]',
              '[data-popover-backdrop]',
              '[data-nova-conversa-gaveta]',
              '[data-nova-conversa-fundo]',
              '[data-guia-na-tela]',
              '[data-ligacao-na-frente]',
            ],
          },
        ]"
        class="flex items-start p-1 w-fit h-fit relative order-1 xs:top-24 top-28 transition-all bg-n-solid-2 border border-n-weak duration-500 ease-in-out"
        :class="[
          isContactSidebarOpen
            ? 'justify-end ltr:rounded-l-full rtl:rounded-r-full ltr:rounded-r-none rtl:rounded-l-none'
            : 'justify-center rounded-full ltr:mr-6 rtl:ml-6',
        ]"
      >
        <Button
          ghost
          slate
          sm
          class="!rounded-full rtl:rotate-180"
          :class="{ 'bg-n-alpha-2': isContactSidebarOpen }"
          :icon="
            isContactSidebarOpen
              ? 'i-lucide-panel-right-close'
              : 'i-lucide-panel-right-open'
          "
          data-contact-sidebar-toggle
          :aria-expanded="isContactSidebarOpen"
          :aria-label="
            $t(
              isContactSidebarOpen
                ? 'RELATIONSHIPS.CLOSE_PANEL'
                : 'RELATIONSHIPS.OPEN_PANEL'
            )
          "
          @click="handleConversationSidebarToggle"
        />
      </div>

      <Transition
        enter-active-class="transition-transform duration-200 ease-in-out"
        leave-active-class="transition-transform duration-200 ease-in-out"
        enter-from-class="ltr:translate-x-full rtl:-translate-x-full"
        enter-to-class="ltr:translate-x-0 rtl:-translate-x-0"
        leave-from-class="ltr:translate-x-0 rtl:-translate-x-0"
        leave-to-class="ltr:translate-x-full rtl:-translate-x-full"
      >
        <div
          v-if="isContactSidebarOpen"
          id="contact-sidebar-content"
          class="order-2 flex flex-col bg-n-solid-2 ltr:border-l rtl:border-r border-n-weak shadow-lg"
          :class="
            relationshipsLayout
              ? 'w-[calc(100%-3rem)] sm:w-[37rem] max-w-[calc(100%-3rem)]'
              : 'w-[85%] sm:w-[50%]'
          "
        >
          <div class="shrink-0">
            <slot name="sidebarHeader" context="mobile" />
          </div>
          <div class="flex-1 min-h-0 overflow-y-auto pb-6 pt-3">
            <slot name="sidebar" context="mobile" />
          </div>
        </div>
      </Transition>
    </div>
  </section>
</template>
