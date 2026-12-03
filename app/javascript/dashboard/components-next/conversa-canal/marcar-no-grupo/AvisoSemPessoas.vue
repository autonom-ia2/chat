<script setup>
// A lista de pessoas do grupo não abriu: a mensagem vai, sem marcar ninguém (#3329). Só enquanto houver um @ no texto.
import { CLASSES_DO_SEPARADOR_DE_DIA } from '../visualWhatsapp';

defineProps({
  // O de useMarcarNoGrupo; null fora de grupo.
  grupo: { type: Object, default: null },
  texto: { type: String, default: '' },
  isOnPrivateNote: { type: Boolean, default: false },
});
</script>

<template>
  <p
    v-if="grupo?.falhou && !isOnPrivateNote && texto.includes('@')"
    role="status"
    class="flex items-start gap-1.5 w-fit mx-4 md:mx-8 mb-2"
    :class="CLASSES_DO_SEPARADOR_DE_DIA"
  >
    <span
      class="i-lucide-info size-3.5 mt-px flex-shrink-0"
      aria-hidden="true"
    />
    {{ $t('CONVERSA_CANAL.MARCAR_NO_GRUPO.NAO_CARREGOU') }}
  </p>
</template>
