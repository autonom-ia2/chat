<script setup>
// #3614 — o telefone do canal com a bandeira do país e o número como o país escreve, sem o DDI: [BR] (11) 97654-3210.
// A bandeira é SVG (flag-icons), não emoji: no Windows o emoji vira as letras "BR". Quem usa leitor de tela ouve o nome
// do país antes do número, já que a bandeira é só imagem. O que não é telefone aparece como veio.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Flag from 'dashboard/components-next/flag/Flag.vue';
import { telefoneComBandeira } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import { idiomaDoPainel } from 'dashboard/components-next/conversa-canal/dataDaConversa';

const props = defineProps({
  texto: { type: String, default: '' },
});

const { locale } = useI18n();
const telefone = computed(() => telefoneComBandeira(props.texto));
const nomeDoPais = computed(() => {
  const { pais } = telefone.value;
  if (!pais) return '';
  const nomes = new Intl.DisplayNames([idiomaDoPainel(locale.value)], {
    type: 'region',
  });
  return `${nomes.of(pais) || pais} `;
});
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
    <span class="sr-only" data-nome-do-pais>{{ nomeDoPais }}</span>
    <span class="truncate">{{ telefone.numero }}</span>
  </span>
  <template v-else>{{ telefone.numero }}</template>
</template>
