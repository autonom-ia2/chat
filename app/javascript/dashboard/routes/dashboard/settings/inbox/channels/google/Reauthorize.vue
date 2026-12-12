<script setup>
import { ref, computed } from 'vue';
import InboxReconnectionRequired from '../../components/InboxReconnectionRequired.vue';
import googleClient from 'dashboard/api/channel/googleClient';

import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';

const props = defineProps({
  inbox: {
    type: Object,
    default: () => ({}),
  },
  // #3669: a tela do canal no desenho novo mostra a falha no cartão do topo; o aviso que some sozinho só repetiria.
  avisoNoTopo: { type: Boolean, default: false },
});

const emit = defineEmits(['falhou']);
const { t } = useI18n();

const isRequestingAuthorization = ref(false);

const inboxEmail = computed(() => {
  if (props.inbox.imap_login && props.inbox.imap_enabled) {
    return props.inbox.imap_login;
  }
  return props.inbox.email;
});

async function requestAuthorization() {
  try {
    isRequestingAuthorization.value = true;
    const response = await googleClient.generateAuthorization({
      email: inboxEmail.value,
      inbox_id: props.inbox.id,
    });

    const {
      data: { url },
    } = response;
    window.location.href = url;
  } catch (error) {
    if (!props.avisoNoTopo) useAlert(t('INBOX_MGMT.ADD.GOOGLE.ERROR_MESSAGE'));
    emit('falhou');
  } finally {
    isRequestingAuthorization.value = false;
  }
}

// #3669: o botão do topo da tela do canal pede o mesmo login.
defineExpose({ requestAuthorization });
</script>

<template>
  <InboxReconnectionRequired class="mx-6" @reauthorize="requestAuthorization" />
</template>
