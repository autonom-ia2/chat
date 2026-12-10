<script setup>
// #3614 — o telefone do canal com a bandeira do país e o número como o país escreve, sem o DDI: [BR] (11) 97654-3210.
// A bandeira é SVG (flag-icons), não emoji: no Windows o emoji vira as letras "BR". O que não é telefone aparece como veio.
import { computed } from 'vue';
import Flag from 'dashboard/components-next/flag/Flag.vue';
import { telefoneComBandeira } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';

const props = defineProps({
  texto: { type: String, default: '' },
});

const telefone = computed(() => telefoneComBandeira(props.texto));
</script>

<template>
  <span
    v-if="telefone.pais"
    class="inline-flex items-center max-w-full gap-1.5 align-top"
    :data-pais="telefone.pais"
  >
    <span class="inline-flex overflow-hidden rounded-sm shrink-0">
      <Flag :country="telefone.pais" />
    </span>
    <span class="truncate">{{ telefone.numero }}</span>
  </span>
  <template v-else>{{ telefone.numero }}</template>
</template>
