<script setup>
// A lista de pessoas do grupo não abriu: a mensagem vai, sem marcar ninguém (#3329). Quem usa decide quando, com o
// `avisar` de useMarcarNoGrupo.
import { CLASSES_DO_SEPARADOR_DE_DIA } from '../visualWhatsapp';
</script>

<template>
  <p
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
