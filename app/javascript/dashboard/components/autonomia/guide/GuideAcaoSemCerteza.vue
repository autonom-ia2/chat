<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useLevarAteLa } from 'dashboard/composables/useLevarAteLa';
import Button from 'dashboard/components-next/button/Button.vue';

// #4083 — nem o servidor sabe se a ação foi feita: um botão só, que leva à tela
// onde a pessoa vê. Sem tela que abra para ela, o botão pergunta de novo.
const props = defineProps({
  tela: { type: Object, default: null },
});

const emit = defineEmits(['abrir', 'conferir']);

const { t } = useI18n();
const { destino } = useLevarAteLa();

const abre = computed(() =>
  Boolean(destino(props.tela?.route_name, props.tela?.params))
);

const rotulo = computed(() => {
  if (!abre.value) return t('AUTONOMIA_GUIDE.ACTION.CHECK_AGAIN');
  if (props.tela.route_name === 'inbox_conversation') {
    return t('AUTONOMIA_GUIDE.ACTION.OPEN_CONVERSATION');
  }
  return props.tela.rotulo
    ? t('AUTONOMIA_GUIDE.GO_TO_SCREEN_NAMED', { rotulo: props.tela.rotulo })
    : t('AUTONOMIA_GUIDE.GO_TO_SCREEN');
});

const tocar = () => (abre.value ? emit('abrir', props.tela) : emit('conferir'));
</script>

<template>
  <Button
    data-acao-sem-certeza
    :label="rotulo"
    class="w-full min-h-12 mt-1"
    blue
    @click="tocar"
  />
</template>
