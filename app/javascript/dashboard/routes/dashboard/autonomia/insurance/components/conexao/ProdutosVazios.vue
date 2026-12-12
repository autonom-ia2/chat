<script setup>
import { useI18n } from 'vue-i18n';
import { useAlertasDaConexao } from './useAlertasDaConexao';

// #3703 PR 4 — a lista vazia depois de uma leitura. O que fazer está no passo do topo, com o "Conferir agora".
const { t } = useI18n();
const { semProduto, produtosLidos } = useAlertasDaConexao();
</script>

<template>
  <p
    v-if="semProduto && produtosLidos"
    data-sem-produto
    class="p-4 m-0 text-sm rounded-xl bg-n-alpha-1 text-n-slate-11"
  >
    {{ t('INSURANCE.CONEXAO_NOVA.ALERTA.SEM_PRODUTO.VAZIO') }}
  </p>
</template>
