<script setup>
import { useI18n } from 'vue-i18n';
import TituloDaCena from '../TituloDaCena.vue';
import LinkDaCena from './LinkDaCena.vue';
import OpcaoDaCena from './OpcaoDaCena.vue';

// Quem já tem o número na Meta ou na Twilio: o formulário é o de Canais.
defineProps({ voltar: { type: String, required: true } });
const emit = defineEmits(['abrir', 'voltar']);

const { t } = useI18n();
const texto = chave => t(`ONBOARDING_TRAIL.COM_GUIA.CONECTAR.${chave}`);
const FORMAS = { META: 'whatsapp_manual', TWILIO: 'twilio' };
</script>

<template>
  <div>
    <TituloDaCena>{{ texto('DADOS.TITULO') }}</TituloDaCena>
    <div class="mt-6 grid gap-4 md:mt-8 md:gap-6 md:baixa:mt-4 md:baixa:gap-4">
      <OpcaoDaCena
        v-for="(provedor, forma) in FORMAS"
        :key="forma"
        icone="i-lucide-key-round"
        :titulo="texto(`DADOS.${forma}`)"
        :texto="texto(`DADOS.${forma}_TEXTO`)"
        @click="emit('abrir', provedor)"
      />
    </div>
    <LinkDaCena class="mt-3" :rotulo="voltar" @click="emit('voltar')" />
  </div>
</template>
