<script setup>
// #3669 — a parte "Quem atende" do canal conectado (PR 2). Junta as abas "Agentes"/"Usuários" e "Configuração do Bot"/
// "Agente de IA" com a divisão automática: quem responde primeiro, as pessoas da equipe neste canal e como as conversas
// são divididas. Só aparece com a flag canal_conectado_novo; sem ela, as abas de antes continuam (rollback).
// Quem só pode ver (sem inbox_manage) vê tudo travado; o aviso de quem muda fica no cabeçalho da parte.
import { computed } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import QuemRespondePrimeiro from './QuemRespondePrimeiro.vue';
import PessoasDoCanal from './PessoasDoCanal.vue';
import DivisaoDasConversas from './DivisaoDasConversas.vue';

defineProps({
  inbox: { type: Object, required: true },
});

const conta = useMapGetter('getCurrentAccountId');
const temFlag = useMapGetter('accounts/isFeatureEnabledonAccount');
const podeMudar = usePermissionGranted('inbox_manage');
// A escolha do agente de IA existe onde a aba de antes existia: com os robôs ligados na conta.
const comIa = computed(() =>
  temFlag.value(conta.value, FEATURE_FLAGS.AGENT_BOTS)
);
</script>

<template>
  <div class="flex flex-col gap-6" data-parte-quem-atende>
    <QuemRespondePrimeiro
      v-if="comIa"
      :key="`ia-${inbox.id}`"
      :inbox="inbox"
      :pode-mudar="podeMudar"
    />
    <PessoasDoCanal
      :key="`pessoas-${inbox.id}`"
      :inbox="inbox"
      :pode-mudar="podeMudar"
    />
    <DivisaoDasConversas
      :key="`divisao-${inbox.id}`"
      :inbox="inbox"
      :pode-mudar="podeMudar"
    />
  </div>
</template>
