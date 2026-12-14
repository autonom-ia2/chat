<script setup>
import { computed, watch } from 'vue';
import { useStore } from 'vuex';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import PlanoNaPagina from '../../../agentes/components/pagina/PlanoNaPagina.vue';
import FaixaDaSuspensao from './FaixaDaSuspensao.vue';
import { mostraFaixa } from '../../../agentes/utils/planoDoContratado';
import { usePlanoDaCotacao } from './usePlanoDaCotacao';
import { useAgenteDaCotacao } from '../agente/useAgenteDaCotacao';
import { statusDaConexao } from '../conexao/statusDaConexao';
import { CONNECTION_STATES } from '../../insuranceContract';
import { useCanManage } from 'dashboard/composables/useCanManage';

// #3719 PR 3c — o plano do Agente de Cotação na página, em dois lugares:
// - `topo`: o que para o agente (a suspensão; a pausa do plano, com "OK, quero continuar"), no lugar do destaque;
// - `faixa`: entre o topo e as abas — os dias grátis guardados (o plano começou, o agente ainda não existe), os dias
//   grátis contando e a cobrança (a FaixaDoPlano dos contratados, com a janela da cobrança);
// - `tudo`: os dois juntos, na tela antiga (sem a flag `cotacao_tela_nova`), acima das abas.
// Quem não administra vê a mesma faixa sem botão, com o nome de quem administra (FaixaDoPlano).
const props = defineProps({
  lugar: {
    type: String,
    default: 'faixa',
    validator: v => ['topo', 'faixa', 'tudo'].includes(v),
  },
  // A aba aberta: na Conexão, a faixa dos dias guardados aponta o formulário logo abaixo.
  aba: { type: String, default: 'agente' },
  // #3807: no topo da aba Conexão, o campo da senha nova está logo abaixo do cartão da pausa (TopoDaConexao diz).
  senhaAbaixo: { type: Boolean, default: false },
  // #3807: o cartão está na aba Conexão: o passo 2 não leva a lugar nenhum, a pessoa já está aqui.
  naConexao: { type: Boolean, default: false },
});

const { t } = useI18n();
const store = useStore();
const router = useRouter();
// O passo 2 do cartão da pausa (#3807): a Conexão com o Aggilizador, já no campo da senha.
const irParaSenha = () =>
  router.push({
    name: 'autonomia_insurance_connections',
    query: { aba: 'conexao', acao: 'senha' },
  });
const {
  plano,
  carregar,
  atualizar,
  bloqueada,
  pausadoPeloPlano,
  paradoPeloPlano,
  diasGuardados,
  voltou,
  fonte,
} = usePlanoDaCotacao();
const { agente, nome, estado } = useAgenteDaCotacao();
// Só o que se sabe que não tem agente (o plano diz, ou a leitura do agente): na dúvida, o aviso fala das cotações em
// andamento.
const semAgente = computed(
  () => plano.value?.agente_criado === false || estado.value === 'sem_agente'
);

// #3719 PR 4: o aceite e a parada mudam a pílula do item Cotação no menu (`autonomia_insurance_menu` da conta): relê a
// conta, sem o "carregando" da tela, para o menu acompanhar na hora. A leitura que falha só adia a pílula.
const aoAtualizar = payload => {
  atualizar(payload);
  store.dispatch('accounts/get', { silent: true });
};

const noTopo = computed(() => props.lugar !== 'faixa');
const naFaixa = computed(() => props.lugar !== 'topo');
const dias = computed(() => plano.value?.dias_gratis || 0);
const canManage = useCanManage('insurance_manage');
// Os dias guardados, pela situação: já conectado, só falta criar; na aba Conexão sem conectar, o passo está logo abaixo.
// Sem saber se conectou (null), a faixa não manda conectar.
const textoDosGuardados = computed(() => {
  if (!canManage.value) return t('INSURANCE.PLANO.GUARDADOS_SO_VE');
  if (statusDaConexao.value === CONNECTION_STATES.READY)
    return t('INSURANCE.PLANO.GUARDADOS_CONECTADO');
  return props.aba === 'conexao' && statusDaConexao.value
    ? t('INSURANCE.PLANO.GUARDADOS_CONECTE')
    : t('INSURANCE.PLANO.GUARDADOS_TEXTO');
});

// O agente nasceu com os dias guardados: os dias começam a contar no servidor, e a faixa relê o plano (a contagem e o
// aceite). Só a faixa relê, para o topo e a faixa juntos não lerem duas vezes.
watch(
  () => agente.value?.id,
  (agora, antes) => {
    if (naFaixa.value && agora && !antes && diasGuardados.value) carregar();
  }
);
</script>

<template>
  <FaixaDaSuspensao
    v-if="noTopo && bloqueada"
    :com-titulo="lugar === 'tudo'"
    :com-agente="!semAgente"
  />
  <PlanoNaPagina
    v-else-if="noTopo && pausadoPeloPlano"
    :plano="plano"
    :nome="nome"
    :fonte="fonte"
    :com-passos="lugar === 'topo'"
    :senha-abaixo="senhaAbaixo"
    :na-conexao="naConexao"
    na-cotacao
    @atualizado="aoAtualizar"
    @senha="irParaSenha"
  />
  <template v-if="naFaixa && !paradoPeloPlano">
    <div
      v-if="diasGuardados"
      data-dias-guardados
      role="status"
      class="flex items-start gap-3 px-4 py-3 text-base border rounded-xl bg-n-blue-3 border-n-blue-4 text-n-slate-12"
    >
      <span
        class="mt-0.5 i-lucide-gift size-5 shrink-0 text-n-blue-11"
        aria-hidden="true"
      />
      <span class="flex flex-col gap-1">
        <strong class="font-semibold">
          {{ t('INSURANCE.PLANO.GUARDADOS_TITULO', { dias }, dias) }}
        </strong>
        <span>{{ textoDosGuardados }}</span>
      </span>
    </div>
    <PlanoNaPagina
      v-else-if="mostraFaixa(plano)"
      :plano="plano"
      :nome="nome"
      :fonte="fonte"
      :voltou-no-topo="voltou"
      na-cotacao
      @atualizado="aoAtualizar"
    />
  </template>
</template>
