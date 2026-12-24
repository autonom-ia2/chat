<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useLevarAteLa } from 'dashboard/composables/useLevarAteLa';
import Button from 'dashboard/components-next/button/Button.vue';

// #4083 — nem o servidor sabe se a ação foi feita: a frase e um botão só, que leva
// à tela onde a pessoa vê. Sem tela que abra para ela, o botão pergunta de novo.
// A frase mora aqui para dizer sempre o que o botão faz.
const props = defineProps({
  tela: { type: Object, default: null },
  // #4085 — há outra ação esperando resposta: o botão principal é o dela.
  discreto: { type: Boolean, default: false },
});

const emit = defineEmits(['abrir', 'conferir']);

const { t } = useI18n();
const { destino } = useLevarAteLa();

const abre = computed(() =>
  Boolean(destino(props.tela?.route_name, props.tela?.params))
);

const naConversa = computed(
  () => props.tela?.route_name === 'inbox_conversation'
);

const frase = computed(() => {
  if (!abre.value) return t('AUTONOMIA_GUIDE.ACTION.NOT_SURE_CHECK');
  return naConversa.value
    ? t('AUTONOMIA_GUIDE.ACTION.NOT_SURE_CONVERSATION')
    : t('AUTONOMIA_GUIDE.ACTION.NOT_SURE_SCREEN');
});

const rotulo = computed(() => {
  if (!abre.value) return t('AUTONOMIA_GUIDE.ACTION.CHECK_AGAIN');
  if (naConversa.value) return t('AUTONOMIA_GUIDE.ACTION.OPEN_CONVERSATION');
  return props.tela.rotulo
    ? t('AUTONOMIA_GUIDE.GO_TO_SCREEN_NAMED', { rotulo: props.tela.rotulo })
    : t('AUTONOMIA_GUIDE.GO_TO_SCREEN');
});

const tocar = () => (abre.value ? emit('abrir', props.tela) : emit('conferir'));
</script>

<template>
  <p class="mb-0 mt-4 text-sm font-medium break-words text-n-slate-12">
    {{ frase }}
  </p>
  <Button
    data-acao-sem-certeza
    :label="rotulo"
    class="w-full min-h-12 mt-1"
    :class="{ '-outline-offset-1': discreto }"
    :color="discreto ? 'slate' : 'blue'"
    :variant="discreto ? 'outline' : 'solid'"
    @click="tocar"
  />
</template>
