<script setup>
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import AcaoDaCena from '../com-guia/conectar/AcaoDaCena.vue';
import EsperaDaCena from '../com-guia/conectar/EsperaDaCena.vue';
import LinkDaCena from '../com-guia/conectar/LinkDaCena.vue';
import TituloDaCena from '../com-guia/TituloDaCena.vue';

// Ninguém espera: é a hora de ligar os avisos.
defineProps({
  // perguntar | ligou | nao | sem
  avisos: { type: String, required: true },
});
const emit = defineEmits(['ligar', 'ver']);

const { t } = useI18n();
const RAIZ = 'ONBOARDING_TRAIL.COM_GUIA.COLEGA';
const texto = chave => t(`${RAIZ}.${chave}`);
</script>

<template>
  <div>
    <TituloDaCena>{{ texto('EM_DIA.TITULO') }}</TituloDaCena>
    <EsperaDaCena class="mt-2" :texto="texto('EM_DIA.ESPERA')" />
    <AcaoDaCena>
      <Button
        v-if="avisos === 'perguntar'"
        lg
        class="!rounded-xl font-semibold"
        icon="i-lucide-bell"
        :label="texto('EM_DIA.BOTAO')"
        @click="emit('ligar')"
      />
      <Button
        v-else
        lg
        class="!rounded-xl font-semibold"
        icon="i-lucide-arrow-right"
        trailing-icon
        :label="texto('VER')"
        @click="emit('ver')"
      />
    </AcaoDaCena>
    <LinkDaCena
      v-if="avisos === 'perguntar'"
      class="mt-3"
      :rotulo="texto('VER')"
      @click="emit('ver')"
    />
  </div>
</template>
