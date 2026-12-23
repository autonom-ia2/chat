<script setup>
import { computed, ref } from 'vue';
import { useAccount } from 'dashboard/composables/useAccount';

// O logo que veio do site da empresa; sem ele, as iniciais do nome. O logo da
// conta é do domínio do e-mail do cadastro, que pode ser de outra empresa.
const props = defineProps({
  nome: { type: String, default: '' },
  site: { type: String, default: '' },
});

const { currentAccount } = useAccount();
const falhou = ref(false);

const logo = computed(() => {
  const { logos, domain } =
    currentAccount.value?.custom_attributes?.brand_info || {};
  const doSite =
    Boolean(props.site) && `.${domain || ''}`.endsWith(`.${props.site}`);
  if (falhou.value || !doSite || !logos?.length) return '';
  const quadrado = logos.find(item => item.resolution?.aspect_ratio === 1);
  return (quadrado || logos[0])?.url || '';
});

const iniciais = computed(() =>
  props.nome
    .split(' ')
    .filter(palavra => palavra.length > 2)
    .slice(0, 2)
    .map(palavra => palavra[0].toUpperCase())
    .join('')
);
</script>

<template>
  <span
    class="grid shrink-0 place-items-center overflow-hidden bg-white font-bold text-n-heroi"
  >
    <img
      v-if="logo"
      :src="logo"
      alt=""
      class="size-full object-contain"
      @error="falhou = true"
    />
    <template v-else-if="iniciais">{{ iniciais }}</template>
    <span v-else class="i-lucide-store size-1/2" aria-hidden="true" />
  </span>
</template>
