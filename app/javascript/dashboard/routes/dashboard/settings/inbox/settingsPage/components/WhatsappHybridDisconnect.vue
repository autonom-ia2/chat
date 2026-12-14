<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Button from 'dashboard/components-next/button/Button.vue';

// chat#1487 — desconectar tira o aparelho do celular e exige QR novo para voltar: confirma antes e lembra que
// "Pausar" existe para parar só por um tempo.
// #3451: enquanto a conexão espera o IP (`giveUp`), não há celular ligado nem "Pausar": o botão vira "Desistir", com o
// texto verdadeiro desse momento.
const props = defineProps({
  isBusy: { type: Boolean, default: false },
  giveUp: { type: Boolean, default: false },
  // #3868: com o celular já desconectado, "Desconectar o celular" confundia; o botão diz o que faz de fato.
  stopped: { type: Boolean, default: false },
});

const emit = defineEmits(['confirm']);

const { t } = useI18n();
const dialogRef = ref(null);
const texts = computed(() =>
  props.giveUp
    ? {
        label: t('INBOX_MGMT.WHATSAPP_HYBRID.GIVE_UP.LABEL'),
        title: t('INBOX_MGMT.WHATSAPP_HYBRID.GIVE_UP.CONFIRM.TITLE'),
        text: t('INBOX_MGMT.WHATSAPP_HYBRID.GIVE_UP.CONFIRM.TEXT'),
        confirm: t('INBOX_MGMT.WHATSAPP_HYBRID.GIVE_UP.CONFIRM.CONFIRM'),
      }
    : {
        label: props.stopped
          ? t('INBOX_MGMT.WHATSAPP_HYBRID.REMOVE_PHONE')
          : t('INBOX_MGMT.WHATSAPP_HYBRID.DISCONNECT'),
        title: t('INBOX_MGMT.WHATSAPP_HYBRID.DISCONNECT_CONFIRM.TITLE'),
        text: t('INBOX_MGMT.WHATSAPP_HYBRID.DISCONNECT_CONFIRM.TEXT'),
        confirm: t('INBOX_MGMT.WHATSAPP_HYBRID.DISCONNECT_CONFIRM.CONFIRM'),
      }
);

const confirm = () => {
  emit('confirm');
  dialogRef.value?.close();
};
</script>

<template>
  <Button
    data-disconnect
    :is-loading="isBusy"
    color="ruby"
    variant="ghost"
    icon="i-lucide-unplug"
    class="min-h-11"
    :label="texts.label"
    @click="dialogRef?.open()"
  />
  <Dialog
    ref="dialogRef"
    type="alert"
    :title="texts.title"
    :description="texts.text"
    :confirm-button-label="texts.confirm"
    :cancel-button-label="$t('INBOX_MGMT.WHATSAPP_HYBRID.PAUSE.CANCEL')"
    @confirm="confirm"
  />
</template>
