<script setup>
import { computed } from 'vue';
import { MESSAGE_TYPE } from 'widget/helpers/constants';
import { useMessageFormatter } from 'shared/composables/useMessageFormatter';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import { ultimaEFigurinha } from 'dashboard/components-next/conversa-canal/figurinha';
import { ultimaEVisualizacaoUnica } from 'dashboard/components-next/conversa-canal/visualizacaoUnica';
import { usePeleDaMensagem } from 'dashboard/components-next/conversa-canal/usePeleDaConversa';
import { useNotaDoConector } from 'dashboard/components-next/conversa-canal/useNotaDoConector';
import { textoDaMensagem } from 'dashboard/components-next/conversa-canal/ecoDoCelular';
import { useTextoDoGrupo } from 'dashboard/components-next/conversa-canal/nomeNoGrupo';

const props = defineProps({
  message: {
    type: Object,
    required: true,
  },
  showMessageType: {
    type: Boolean,
    default: true,
  },
  defaultEmptyMessage: {
    type: String,
    default: '',
  },
  multiLine: {
    type: Boolean,
    default: false,
  },
});

const { getPlainText } = useMessageFormatter();
// #1941: a nota técnica antiga do conector WAHA aparece como aviso, com o texto curto.
const notaDoConector = useNotaDoConector(() => props.message);

const attachmentIcons = {
  image: 'i-lucide-image',
  audio: 'i-lucide-headphones',
  video: 'i-lucide-video',
  file: 'i-lucide-file',
  location: 'i-lucide-map-pin',
  fallback: 'i-lucide-link-2',
};

const messageByAgent = computed(() => {
  const { message_type: messageType } = props.message;
  return !notaDoConector.value && messageType === MESSAGE_TYPE.OUTGOING;
});

const isMessageAnActivity = computed(() => {
  const { message_type: messageType } = props.message;
  return notaDoConector.value || messageType === MESSAGE_TYPE.ACTIVITY;
});

const isMessagePrivate = computed(() => {
  const { private: isPrivate } = props.message;
  return !notaDoConector.value && isPrivate;
});

// #1941: mandada pelo celular, sem o prefixo do conector WAHA. Sem a marca, o texto de sempre.
// #3329: no grupo, só o nome de quem falou, sem o código do WhatsApp.
const textoDoGrupo = useTextoDoGrupo();
const textoDaPrevia = computed(() =>
  textoDoGrupo(
    props.message,
    textoDaMensagem(props.message.content, props.message.content_attributes)
  )
);

const parsedLastMessage = computed(() => {
  const { content_attributes: contentAttributes } = props.message;
  const { email: { subject } = {} } = contentAttributes || {};
  return getPlainText(subject || textoDaPrevia.value);
});

const lastMessageFileType = computed(() => {
  const [{ file_type: fileType } = {}] = props.message.attachments;
  return fileType;
});

// #1702: com a pele do WhatsApp, figurinha aparece como "Figurinha", não como foto,
// e visualização única com o rótulo dela. Sem a pele, a prévia de sempre.
const pele = usePeleDaMensagem(() => props.message);

const lastMessageIsSticker = computed(
  () => Boolean(pele.value) && ultimaEFigurinha(props.message)
);

const attachmentIcon = computed(() => {
  if (lastMessageIsSticker.value) return 'i-lucide-sticker';
  return attachmentIcons[lastMessageFileType.value];
});

const attachmentMessageContent = computed(() => {
  if (lastMessageIsSticker.value) return 'CONVERSA_CANAL.MIDIA.FIGURINHA';
  if (pele.value && ultimaEVisualizacaoUnica(props.message)) {
    return 'CONVERSA_CANAL.VISUALIZACAO_UNICA.ROTULO';
  }
  return `CHAT_LIST.ATTACHMENTS.${lastMessageFileType.value}.CONTENT`;
});

const isMessageSticker = computed(() => {
  return props.message && props.message.content_type === 'sticker';
});
</script>

<template>
  <div
    class="min-w-0 text-sm"
    :class="
      multiLine
        ? 'flex items-start gap-1'
        : 'grid grid-cols-[auto_1fr] items-center gap-1'
    "
  >
    <template v-if="showMessageType && !multiLine">
      <Icon
        v-if="isMessagePrivate"
        icon="i-lucide-lock-keyhole"
        class="size-3.5"
      />
      <Icon
        v-else-if="messageByAgent"
        icon="i-lucide-undo-2"
        class="size-3.5"
      />
      <Icon
        v-else-if="isMessageAnActivity"
        icon="i-lucide-info"
        class="size-3.5"
      />
    </template>

    <span
      class="min-w-0 text-body-main"
      :class="multiLine ? 'line-clamp-2' : 'truncate'"
    >
      <!-- Case for previous and conversation conversation card -->
      <template v-if="showMessageType && multiLine">
        <Icon
          v-if="isMessagePrivate"
          icon="i-lucide-lock-keyhole"
          class="inline-block align-middle size-3.5 ltr:mr-1 rtl:ml-1"
        />
        <Icon
          v-else-if="messageByAgent"
          icon="i-lucide-undo-2"
          class="inline-block align-middle size-3.5 ltr:mr-1 rtl:ml-1"
        />
        <Icon
          v-else-if="isMessageAnActivity"
          icon="i-lucide-info"
          class="inline-block align-middle size-3.5 ltr:mr-1 rtl:ml-1"
        />
      </template>
      <span
        v-if="message.content && isMessageSticker"
        class="inline-grid grid-flow-col auto-cols-max items-center gap-1"
      >
        <Icon icon="i-lucide-image" class="size-3.5" />
        {{ $t('CHAT_LIST.ATTACHMENTS.image.CONTENT') }}
      </span>

      <template v-else-if="notaDoConector">
        {{ $t('CONVERSA_CANAL.NOTA_DO_CONECTOR.AVISO') }}
      </template>

      <template v-else-if="textoDaPrevia">
        {{ parsedLastMessage }}
      </template>

      <span
        v-else-if="message.attachments"
        class="inline-block align-middle truncate"
      >
        <Icon
          v-if="attachmentIcon && showMessageType"
          :icon="attachmentIcon"
          class="inline-block align-middle size-3.5 ltr:mr-1 rtl:ml-1"
        />
        <span class="inline-block align-middle">
          {{ $t(attachmentMessageContent) }}
        </span>
      </span>

      <template v-else>
        {{ defaultEmptyMessage || $t('CHAT_LIST.NO_CONTENT') }}
      </template>
    </span>
  </div>
</template>
