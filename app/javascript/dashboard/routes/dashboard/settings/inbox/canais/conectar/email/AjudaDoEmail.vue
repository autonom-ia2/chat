<script setup>
// #3793 PR 5 — "Pedir ajuda com este passo": o e-mail pronto à equipe da plataforma, com a conta, o e-mail que a pessoa
// está conectando, o passo e o erro, para ninguém precisar perguntar. Sem endereço na instalação, leva à Central.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import PedirAjudaAEquipe from '../PedirAjudaAEquipe.vue';

const props = defineProps({
  // Chave em CONECTAR_EMAIL.AJUDA.MOTIVO.
  motivo: { type: String, default: 'PASSO' },
  email: { type: String, default: '' },
  passo: { type: String, default: '' },
  erro: { type: String, default: '' },
  rotulo: { type: String, default: '' },
  discreto: { type: Boolean, default: false },
  principal: { type: Boolean, default: false },
});

const { t } = useI18n();
const linhas = computed(() => [
  ...(props.email
    ? [t('CONECTAR_EMAIL.AJUDA.EMAIL', { email: props.email })]
    : []),
  ...(props.passo
    ? [t('CONECTAR_EMAIL.AJUDA.PASSO', { passo: props.passo })]
    : []),
  ...(props.erro ? [t('CONECTAR_EMAIL.AJUDA.ERRO', { erro: props.erro })] : []),
]);
</script>

<template>
  <PedirAjudaAEquipe
    prefixo="CONECTAR_EMAIL.AJUDA"
    :motivo="motivo"
    :linhas="linhas"
    :rotulo="rotulo || $t('CONECTAR_EMAIL.AJUDA.BOTAO')"
    :discreto="discreto"
    :principal="principal"
  />
</template>
