<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

import { useMessageContext } from '../provider.js';
import BaseAttachmentBubble from './BaseAttachment.vue';
import FileIcon from 'next/icon/FileIcon.vue';
import BaseBubble from './Base.vue';
import DocumentoDoWhatsapp from '../../conversa-canal/midia/DocumentoDoWhatsapp.vue';
import { usePele } from '../../conversa-canal/pele';
import VisualizadorDoDocumento from '../../conversa-canal/midia/VisualizadorDoDocumento.vue';
import GalleryView from 'dashboard/components/widgets/conversation/components/GalleryView.vue';
import { useAbrirDocumento } from '../../conversa-canal/midia/useAbrirDocumento';
import { nomeDoArquivo } from '../../conversa-canal/midia/tamanhoDoArquivo';

// #1702: com a pele do WhatsApp, o cartão de documento do app.
const pele = usePele();

const { attachments } = useMessageContext();

const { t } = useI18n();

const url = computed(() => {
  return attachments.value[0].dataUrl;
});

const fileName = computed(() => {
  if (url.value) {
    const filename = url.value.substring(url.value.lastIndexOf('/') + 1);
    return filename || t('CONVERSATION.UNKNOWN_FILE_TYPE');
  }
  return t('CONVERSATION.UNKNOWN_FILE_TYPE');
});

const fileType = computed(() => {
  return fileName.value.split('.').pop();
});

// #3466: nos outros canais também, o documento abre sem baixar (PDF no visualizador,
// foto na galeria, no celular o visualizador do aparelho); o resto continua baixando.
const anexo = computed(() => attachments.value[0] || {});
// Nome com "%" solto não derruba o balão (nomeDoArquivo tolera o decode que falha).
const nome = computed(
  () => nomeDoArquivo(anexo.value) || t('CONVERSATION.UNKNOWN_FILE_TYPE')
);
const { modo, aberto, peloTeclado, detalhe, fotoParaGaleria, tocar, fechar } =
  useAbrirDocumento({ anexo, nome });
const acao = computed(() =>
  modo.value === 'baixar'
    ? { href: url.value, label: t('CONVERSATION.DOWNLOAD') }
    : { onClick: tocar, label: t('CONVERSA_CANAL.DOCUMENTO.ABRIR_CURTO') }
);
</script>

<template>
  <BaseBubble v-if="pele" data-bubble-name="attachment">
    <DocumentoDoWhatsapp />
  </BaseBubble>
  <BaseAttachmentBubble
    v-else
    icon="i-teenyicons-user-circle-solid"
    icon-bg-color="bg-n-alpha-3 dark:bg-n-alpha-white"
    sender-translation-key="CONVERSATION.SHARED_ATTACHMENT.FILE"
    :content="nome"
    :action="acao"
  >
    <template #icon>
      <FileIcon :file-type="fileType" class="size-4" />
    </template>
  </BaseAttachmentBubble>
  <VisualizadorDoDocumento
    v-if="!pele && aberto && modo === 'pdf'"
    :anexo="anexo"
    :nome="nome"
    :detalhe="detalhe"
    :pelo-teclado="peloTeclado"
    @fechar="fechar"
  />
  <GalleryView
    v-if="!pele && aberto && modo === 'imagem'"
    v-model:show="aberto"
    :attachment="fotoParaGaleria"
    :all-attachments="[fotoParaGaleria]"
    @close="fechar"
  />
</template>
