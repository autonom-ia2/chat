<script setup>
// #3669 — a parte "Quem atende" do canal conectado (PR 2). Junta as abas "Agentes"/"Usuários" e "Configuração do Bot"/
// "Agente de IA" com a divisão automática. Régua nova (11/12): a parte abre com a resposta a "Quem responde aqui?", de
// um toque (agente de IA e equipe, ou só a equipe); as pessoas e a divisão ficam recolhidas em "Ajustar". Só aparece com a flag canal_conectado_novo; sem ela, as abas de antes continuam (rollback).
// Quem só pode ver (sem inbox_manage) vê tudo travado; o aviso de quem muda fica no cabeçalho da parte.
import { computed, ref } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import QuemRespondePrimeiro from './QuemRespondePrimeiro.vue';
import PessoasDoCanal from './PessoasDoCanal.vue';
import DivisaoDasConversas from './DivisaoDasConversas.vue';
import NaoCarregou from './NaoCarregou.vue';
import CartaoDaParte from './CartaoDaParte.vue';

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
// O agente de IA que responde primeiro (para o aviso de ninguém marcado) e se a lista ficou sem ninguém.
const agente = ref('');
const ninguem = ref(false);
const marcarPessoas = () => pessoas.value?.mostrar();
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
      @agente="agente = $event"
    >
      <!-- Ninguém marcado em Pessoas: a resposta do topo não pode parecer completa sem isso. -->
      <p
        v-if="ninguem && podeMudar"
        data-falta-marcar
        class="flex flex-col items-start px-4 py-2 m-0 text-sm sm:flex-row sm:items-center gap-x-2 rounded-xl bg-n-amber-2 text-n-amber-12 ring-1 ring-inset ring-n-amber-6"
      >
        <span class="flex items-start flex-1 min-w-0 gap-2 pt-2 sm:pt-0">
          <span
            class="i-lucide-user-x size-4 shrink-0 mt-0.5"
            aria-hidden="true"
          />
          <span data-ninguem>
            {{
              agente
                ? $t(
                    'CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.PESSOAS.NINGUEM.TITULO_IA',
                    { agente }
                  )
                : $t(
                    'CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.PESSOAS.NINGUEM.TITULO'
                  )
            }}
          </span>
        </span>
        <button
          type="button"
          data-marcar-pessoas
          class="inline-flex items-center px-1 font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="marcarPessoas"
        >
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.MARCAR_PESSOAS') }}
        </button>
      </p>
    </QuemRespondePrimeiro>
    <CartaoDaParte
      data-ajustar
      :titulo="$t('CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.AJUSTAR')"
    >
      <div class="flex flex-col -mt-2 divide-y divide-n-weak">
        <PessoasDoCanal
          :key="`pessoas-${inbox.id}`"
          ref="pessoas"
          :inbox="inbox"
          :pode-mudar="podeMudar"
          :falha-no-topo="falhouTudo"
          :aberta-de-inicio="!comIa"
          @ninguem="ninguem = $event"
          @carga="cargaDasPessoas = guardar(cargaDasPessoas, $event)"
        />
        <DivisaoDasConversas
          :key="`divisao-${inbox.id}`"
          :inbox="inbox"
          :pode-mudar="podeMudar"
        />
      </div>
    </CartaoDaParte>
  </div>
</template>
