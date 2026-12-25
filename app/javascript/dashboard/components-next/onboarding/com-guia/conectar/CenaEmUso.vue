<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import { telefoneNoTexto } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import TituloDaCena from '../TituloDaCena.vue';
import AcaoDaCena from './AcaoDaCena.vue';
import PedirAoSuporte from './PedirAoSuporte.vue';

// O número do WhatsApp do celular já atende em outro lugar.
const props = defineProps({
  numero: { type: String, required: true },
  // OUTRA_CONTA, OUTRO_SISTEMA, MESMA_CONTA ou PRESO.
  onde: { type: String, required: true },
});
const emit = defineEmits(['trocar']);
// O que vai escrito no pedido ao suporte, quando não é o próprio `onde`.
const MOTIVO = {
  MESMA_CONTA: 'NUMERO_EM_OUTRO_CANAL',
  PRESO: 'NAO_CONFERE',
};

const { t } = useI18n();
const texto = (chave, dados) =>
  t(`ONBOARDING_TRAIL.COM_GUIA.CONECTAR.EM_USO.${chave}`, dados || {});
const legivel = computed(() =>
  telefoneNoTexto(props.numero)
    .replaceAll(' ', '\u00a0')
    .replaceAll('-', '\u2011')
);
</script>

<template>
  <div>
    <TituloDaCena>{{ texto('TITULO', { numero: legivel }) }}</TituloDaCena>
    <p class="mb-0 mt-2 text-base text-n-slate-11">{{ texto(onde) }}</p>
    <AcaoDaCena>
      <Button
        lg
        class="!rounded-xl font-semibold"
        :label="texto('BOTAO')"
        @click="emit('trocar')"
      />
    </AcaoDaCena>
    <PedirAoSuporte
      class="mt-3"
      :motivo="MOTIVO[onde] || onde"
      :numero="numero"
      :rotulo="texto('SUPORTE')"
    />
  </div>
</template>
