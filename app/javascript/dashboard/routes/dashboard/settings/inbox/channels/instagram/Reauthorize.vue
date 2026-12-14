<script setup>
import { ref } from 'vue';
import InboxReconnectionRequired from '../../components/InboxReconnectionRequired.vue';

import instagramClient from 'dashboard/api/channel/instagramClient';

import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';

const props = defineProps({
  inbox: { type: Object, required: true },
  // #3669: a tela do canal no desenho novo mostra a falha no cartão do topo; o aviso que some sozinho só repetiria.
  avisoNoTopo: { type: Boolean, default: false },
});
const emit = defineEmits(['falhou']);
const { t } = useI18n();

const isRequestingAuthorization = ref(false);

async function requestAuthorization() {
  try {
    isRequestingAuthorization.value = true;
    const response = await instagramClient.generateAuthorization({
      inbox_id: props.inbox.id,
      return_to: 'inbox',
    });

    const {
      data: { url },
    } = response;

    window.location.href = url;
  } catch (error) {
    if (!props.avisoNoTopo) useAlert(t('INBOX_MGMT.ADD.INSTAGRAM.ERROR_AUTH'));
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
