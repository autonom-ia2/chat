<script setup>
import { ref, computed, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useLoadWithRetry } from 'dashboard/composables/loadWithRetry';
import BaseBubble from './Base.vue';
import Button from 'next/button/Button.vue';
import Icon from 'next/icon/Icon.vue';
import { useSnakeCase } from 'dashboard/composables/useTransformKeys';
import { useMessageContext } from '../provider.js';
import { downloadFile } from '@chatwoot/utils';

import GaleriaDaConversa from 'dashboard/components-next/conversa-canal/galeria/GaleriaDaConversa.vue';
import FigurinhaDoWhatsapp from '../../conversa-canal/midia/FigurinhaDoWhatsapp.vue';
import LugarDaFoto from '../../conversa-canal/midia/LugarDaFoto.vue';
import { usePele } from '../../conversa-canal/pele';
import { eFigurinha } from '../../conversa-canal/figurinha';
import { formatoDaMidia } from '../../conversa-canal/midia/proporcaoDaMidia';

const { t } = useI18n();

const { filteredCurrentChatAttachments, attachments } = useMessageContext();

const attachment = computed(() => {
  return attachments.value[0];
});

// #1702: com a pele do WhatsApp, a figurinha fica solta, sem balão, como no app.
const pele = usePele();
const figurinha = computed(
  () => Boolean(pele.value) && eFigurinha(attachment.value)
);

// #1702: com a pele, a foto no tamanho do app, pela proporção dela (medidas do anexo ou,
// sem elas, as da imagem carregada).
const medidasCarregadas = ref({ largura: 0, altura: 0 });
const formatoDaFoto = computed(() => {
  if (!pele.value) return '';
  const largura = attachment.value?.width || medidasCarregadas.value.largura;
  const altura = attachment.value?.height || medidasCarregadas.value.altura;
  return formatoDaMidia(largura, altura);
});
const lerMedidas = ({ target }) => {
  medidasCarregadas.value = {
    largura: target.naturalWidth,
    altura: target.naturalHeight,
  };
};

const { isLoaded, hasError, loadWithRetry } = useLoadWithRetry();

const showGallery = ref(false);
const isDownloading = ref(false);

onMounted(() => {
  if (attachment.value?.dataUrl) {
    loadWithRetry(attachment.value.dataUrl);
  }
});

const downloadAttachment = async () => {
  const { fileType, dataUrl, extension } = attachment.value;
  try {
    isDownloading.value = true;
    await downloadFile({ url: dataUrl, type: fileType, extension });
  } catch (error) {
    useAlert(t('GALLERY_VIEW.ERROR_DOWNLOADING'));
  } finally {
    isDownloading.value = false;
  }
};

const handleImageError = () => {
  hasError.value = true;
};
</script>

<template>
  <BaseBubble
    :class="figurinha ? '' : 'overflow-hidden p-3'"
    :data-bubble-name="figurinha ? 'sticker' : 'image'"
    @click="showGallery = true"
  >
    <div v-if="hasError" class="flex items-center gap-1 text-center rounded-lg">
      <Icon icon="i-lucide-circle-off" class="text-n-slate-11" />
      <p class="mb-0 text-n-slate-11">
        {{ $t('COMPONENTS.MEDIA.IMAGE_UNAVAILABLE') }}
      </p>
    </div>
    <FigurinhaDoWhatsapp
      v-else-if="figurinha"
      :attachment="attachment"
      :carregada="isLoaded"
      @error="handleImageError"
    />
    <div v-else-if="isLoaded" class="relative group rounded-lg overflow-hidden">
      <img
        class="skip-context-menu"
        :class="formatoDaFoto"
        :src="attachment.dataUrl"
        :width="attachment.width"
        :height="attachment.height"
        @load="lerMedidas"
      />
      <div
        class="inset-0 p-2 pointer-events-none absolute bg-gradient-to-tl from-n-slate-12/30 dark:from-n-slate-1/50 via-transparent to-transparent hidden group-hover:flex"
      />
      <div class="absolute right-2 bottom-2 hidden group-hover:flex gap-2">
        <Button xs solid slate icon="i-lucide-expand" class="opacity-60" />
        <Button
          xs
          solid
          slate
          icon="i-lucide-download"
          class="opacity-60"
          :is-loading="isDownloading"
          :disabled="isDownloading"
          @click.stop="downloadAttachment"
        />
      </div>
    </div>
    <LugarDaFoto
      v-else
      class="rounded-lg"
      :class="formatoDaFoto || 'max-w-full h-auto'"
      :largura="attachment.width"
      :altura="attachment.height"
    />
  </BaseBubble>
  <GaleriaDaConversa
    v-if="showGallery"
    v-model:show="showGallery"
    :attachment="useSnakeCase(attachment)"
    :all-attachments="filteredCurrentChatAttachments"
    @error="handleImageError"
    @close="() => (showGallery = false)"
  />
</template>
