<script setup>
import PedirAjudaAEquipe from 'dashboard/routes/dashboard/settings/inbox/canais/conectar/PedirAjudaAEquipe.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import LinkDaCena from './LinkDaCena.vue';

// O pedido já escrito, com a conta, o número e o que aconteceu: o mesmo das
// telas de Canais, com o desenho da cena.
defineProps({
  rotulo: { type: String, required: true },
  motivo: { type: String, required: true },
  numero: { type: String, default: '' },
  caixa: { type: Object, default: null },
  oficial: { type: Boolean, default: false },
  // Onde estão o assunto e os motivos, quando não é sobre conectar.
  prefixo: { type: String, default: '' },
  // É a ação principal da cena.
  principal: { type: Boolean, default: false },
});
</script>

<template>
  <PedirAjudaAEquipe
    :motivo="motivo"
    :numero="numero"
    :caixa="caixa"
    :oficial="oficial"
    :prefixo="prefixo"
    :class="{ '!w-auto': !principal }"
  >
    <template #botao="{ pedir }">
      <Button
        v-if="principal"
        lg
        class="!rounded-xl font-semibold max-md:w-full"
        :label="rotulo"
        @click="pedir"
      />
      <LinkDaCena v-else :rotulo="rotulo" @click="pedir" />
    </template>
  </PedirAjudaAEquipe>
</template>
