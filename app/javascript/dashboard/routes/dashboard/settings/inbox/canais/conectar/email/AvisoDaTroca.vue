<script setup>
// #3793 — trocar a chave do Google ou da Microsoft que já conectou e-mails desta conta: a renovação de cada um usa a chave
// da conta, então com a chave nova cada e-mail precisa entrar de novo, uma vez. O aviso só aparece quando há algum.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import { useContextoDoEmail } from './contexto';

const { t } = useI18n();
const ctx = useContextoDoEmail();
const n = computed(() =>
  ctx.chave.value.configurada ? ctx.chave.value.caixas || 0 : 0
);
const uma = computed(() => n.value === 1);
</script>

<template>
  <AvisoDaJornada
    v-if="n > 0"
    data-aviso-da-troca
    icone="i-lucide-refresh-cw"
    :titulo="
      uma
        ? t('CONECTAR_EMAIL.CONFERIR.TROCA_UMA_TITULO')
        : t('CONECTAR_EMAIL.CONFERIR.TROCA_VARIAS_TITULO', { n })
    "
    :texto="
      uma
        ? t('CONECTAR_EMAIL.CONFERIR.TROCA_UMA_TEXTO')
        : t('CONECTAR_EMAIL.CONFERIR.TROCA_VARIAS_TEXTO')
    "
  />
</template>
