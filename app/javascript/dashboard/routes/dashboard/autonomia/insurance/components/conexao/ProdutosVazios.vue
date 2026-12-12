<script setup>
import { useI18n } from 'vue-i18n';
import { useConexaoDaCotacao } from './useConexaoDaCotacao';
import { useAlertasDaConexao } from './useAlertasDaConexao';
import { quando } from './quando';

// #3703 PR 4 — a lista vazia depois de uma leitura, com a hora dela: depois do "Conferir agora" do topo, a pessoa vê
// que a leitura aconteceu e que o vazio é do Aggilizador.
const { t } = useI18n();
const { conexao } = useConexaoDaCotacao();
const { semProduto, produtosLidos } = useAlertasDaConexao();
</script>

<template>
  <p
    v-if="semProduto && produtosLidos"
    data-sem-produto
    class="p-4 m-0 text-sm rounded-xl bg-n-alpha-1 text-n-slate-11"
  >
    {{
      t('INSURANCE.CONEXAO_NOVA.ALERTA.SEM_PRODUTO.VAZIO', {
        quando: quando(t, conexao.last_capability_scan_at),
      })
    }}
  </p>
</template>
