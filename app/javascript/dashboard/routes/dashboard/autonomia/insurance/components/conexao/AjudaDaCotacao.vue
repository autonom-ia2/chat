<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import PedirAjudaAEquipe from 'dashboard/routes/dashboard/settings/inbox/canais/conectar/PedirAjudaAEquipe.vue';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import { useConexaoDaCotacao } from './useConexaoDaCotacao';
import { quando } from './quando';

// #3703 PR 3 — "Pedir ajuda ao suporte" na aba Conexão: o mesmo do Canais (decisão 9), com o e-mail pronto já dizendo
// o que aconteceu, a situação da conexão e desde quando. Se o e-mail não abrir, o endereço aparece com o botão de
// copiar; sem endereço na instalação, leva à Central de Ajuda. O botão é o do módulo (AgenteBotao).
const props = defineProps({
  // Chave em INSURANCE.CONEXAO_NOVA.FALHA.AJUDA.MOTIVO.
  motivo: { type: String, required: true },
  // principal (cheio) | contorno | link (discreto, no pé de um aviso).
  variante: { type: String, default: 'contorno' },
  rotulo: { type: String, default: '' },
});

const { t } = useI18n();
const NS = 'INSURANCE.CONEXAO_NOVA.FALHA.AJUDA';
const { conexao } = useConexaoDaCotacao();

// O que a equipe precisa para não ter de perguntar: o estado, o código da causa e desde quando. Nunca o login nem a
// senha.
const linhas = computed(() => {
  const c = conexao.value;
  const desde = quando(t, c.fora_desde);
  return [
    t(`${NS}.SITUACAO`, {
      status: c.status || '-',
      codigo: c.failure?.cause || '-',
    }),
    ...(desde ? [t(`${NS}.DESDE`, { quando: desde })] : []),
  ];
});

const texto = computed(
  () => props.rotulo || t('INSURANCE.CONEXAO_NOVA.NAO_ABRIU.AJUDA')
);
</script>

<template>
  <PedirAjudaAEquipe
    data-ajuda-da-cotacao
    :motivo="motivo"
    :prefixo="NS"
    :linhas="linhas"
    :rotulo="texto"
  >
    <template #botao="{ pedir }">
      <button
        v-if="variante === 'link'"
        type="button"
        data-pedir-ajuda
        class="inline-flex items-center gap-1.5 p-0 text-sm font-medium text-left bg-transparent border-0 rounded min-h-11 text-n-blue-11 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="pedir"
      >
        <span class="i-lucide-life-buoy size-4 shrink-0" aria-hidden="true" />
        {{ texto }}
      </button>
      <AgenteBotao
        v-else
        data-pedir-ajuda
        tamanho="lg"
        icone="i-lucide-life-buoy"
        :variante="variante === 'principal' ? 'primario' : 'contorno'"
        @click="pedir"
      >
        {{ texto }}
      </AgenteBotao>
    </template>
  </PedirAjudaAEquipe>
</template>
