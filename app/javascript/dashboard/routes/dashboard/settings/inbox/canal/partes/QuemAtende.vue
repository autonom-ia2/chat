<script setup>
// #3669 — a parte "Quem atende" do canal conectado (PR 2). Junta as abas "Agentes"/"Usuários" e "Configuração do Bot"/
// "Agente de IA" com a divisão automática: quem responde primeiro, as pessoas da equipe neste canal e como as conversas
// são divididas. Só aparece com a flag canal_conectado_novo; sem ela, as abas de antes continuam (rollback).
// Quem só pode ver (sem inbox_manage) vê tudo travado; o aviso de quem muda fica no cabeçalho da parte.
import { computed, ref } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import QuemRespondePrimeiro from './QuemRespondePrimeiro.vue';
import PessoasDoCanal from './PessoasDoCanal.vue';
import DivisaoDasConversas from './DivisaoDasConversas.vue';
import NaoCarregou from './NaoCarregou.vue';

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

// Quando a internet cai, os dois cartões que leem do servidor falham juntos: em vez de dois avisos iguais, um só no topo,
// e "Carregar agora" recarrega os dois.
const cargaDoPrimeiro = ref('');
const cargaDasPessoas = ref('');
const primeiro = ref(null);
const pessoas = ref(null);
const FALHAS = ['falhou', 'parada'];
const falhouTudo = computed(
  () =>
    comIa.value &&
    FALHAS.includes(cargaDoPrimeiro.value) &&
    FALHAS.includes(cargaDasPessoas.value)
);
const paradaTudo = computed(
  () => cargaDoPrimeiro.value === 'parada' || cargaDasPessoas.value === 'parada'
);
// Durante a nova tentativa (sozinha ou pelo botão), a falha de antes continua valendo até a resposta: o aviso não some
// e volta a cada 10 segundos.
const guardar = (atual, novo) =>
  novo === 'carregando' && FALHAS.includes(atual) ? atual : novo;
const carregarTudo = () => {
  primeiro.value?.carregar();
  pessoas.value?.carregar();
};
</script>

<template>
  <div class="flex flex-col gap-6" data-parte-quem-atende>
    <NaoCarregou
      v-if="falhouTudo"
      data-nao-abriu
      :titulo="$t('CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.NAO_ABRIU')"
      :caixa="inbox"
      motivo="QUEM_ATENDE"
      :parada="paradaTudo"
      @carregar="carregarTudo"
    />
    <QuemRespondePrimeiro
      v-if="comIa"
      :key="`ia-${inbox.id}`"
      ref="primeiro"
      :inbox="inbox"
      :pode-mudar="podeMudar"
      :falha-no-topo="falhouTudo"
      @carga="cargaDoPrimeiro = guardar(cargaDoPrimeiro, $event)"
    />
    <PessoasDoCanal
      :key="`pessoas-${inbox.id}`"
      ref="pessoas"
      :inbox="inbox"
      :pode-mudar="podeMudar"
      :falha-no-topo="falhouTudo"
      @carga="cargaDasPessoas = guardar(cargaDasPessoas, $event)"
    />
    <DivisaoDasConversas
      :key="`divisao-${inbox.id}`"
      :inbox="inbox"
      :pode-mudar="podeMudar"
    />
  </div>
</template>
