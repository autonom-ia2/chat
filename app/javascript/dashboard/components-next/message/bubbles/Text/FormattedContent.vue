<script setup>
import { computed } from 'vue';
import { useMessageContext } from '../../provider.js';

import MessageFormatter from 'shared/helpers/MessageFormatter.js';
import { MESSAGE_TYPES, MESSAGE_VARIANTS } from '../../constants';
import { useFormatoDoWhatsapp } from 'dashboard/components-next/conversa-canal/useFormatoDoWhatsapp';
import { ehEcoDoCelular } from 'dashboard/components-next/conversa-canal/ecoDoCelular';
import { corNoBalao } from 'dashboard/components-next/conversa-canal/marcar-no-grupo/marcacoes';

const props = defineProps({
  content: {
    type: String,
    required: true,
  },
});

const { variant, contentAttributes, messageType } = useMessageContext();
// Pele do WhatsApp (#1732): texto no formato do WhatsApp sai com a formatação do app.
const formatoDoWhatsapp = useFormatoDoWhatsapp();

const formattedContent = computed(() => {
  if (variant.value === MESSAGE_VARIANTS.ACTIVITY) {
    return props.content;
  }

  const html = formatoDoWhatsapp.value
    ? formatoDoWhatsapp.value(props.content)
    : new MessageFormatter(props.content).formattedMessage;

  // #3329: as pessoas marcadas no grupo do WhatsApp, em azul.
  return corNoBalao(html, contentAttributes?.value?.whatsappMentions, {
    doWhatsapp:
      messageType?.value === MESSAGE_TYPES.INCOMING ||
      ehEcoDoCelular(contentAttributes?.value),
  });
});
</script>

<template>
  <span v-dompurify-html="formattedContent" class="prose prose-bubble" />
</template>
