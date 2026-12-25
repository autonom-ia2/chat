<script setup>
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import { telefoneNoTexto } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import { enderecoDoCanal } from 'dashboard/routes/dashboard/settings/inbox/canais/estadoDoCanal';
import CenaFeita from './CenaFeita.vue';

defineProps({
  canal: { type: Object, required: true },
  empresa: { type: String, required: true },
  // A jornada continua sozinha: sem botão.
  segue: { type: Boolean, default: false },
});
const emit = defineEmits(['verConversas']);

const { t } = useI18n();
const texto = (chave, dados) =>
  t(`ONBOARDING_TRAIL.COM_GUIA.CONECTAR.CONECTOU.${chave}`, dados || {});
</script>

<template>
  <CenaFeita
    :titulo="texto('TITULO')"
    :texto="
      texto('TEXTO', {
        numero: telefoneNoTexto(enderecoDoCanal(canal) || canal.name),
        empresa,
      })
    "
  >
    <template v-if="!segue" #default>
      <Button
        lg
        class="!rounded-xl font-semibold"
        icon="i-lucide-arrow-right"
        trailing-icon
        :label="texto('BOTAO')"
        @click="emit('verConversas')"
      />
    </template>
  </CenaFeita>
</template>
