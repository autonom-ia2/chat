<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import NextButton from 'dashboard/components-next/button/Button.vue';
import AutonomiaInsuranceAPI from 'dashboard/api/autonomiaInsurance';
import { useCanManage } from 'dashboard/composables/useCanManage';
import { useBranding } from 'shared/composables/useBranding';
import { useAlert } from 'dashboard/composables';
import AgenteGaveta from '../../agentes/components/AgenteGaveta.vue';
import AgenteBotao from '../../agentes/components/AgenteBotao.vue';
import DadosDaCorretoraForm from '../../agentes/components/DadosDaCorretoraForm.vue';
import CotacaoNaPagina from '../../agentes/components/pagina/CotacaoNaPagina.vue';
import GavetaDaCotacao from '../../agentes/components/pagina/GavetaDaCotacao.vue';
import { erroDoContratado } from '../../agentes/utils/contratado';

// #3704: dentro da moldura nova, o topo da página lê o agente por conta própria; `mudou` leva a ele o agente novo.
const emit = defineEmits(['mudou']);

// Aba Agente (PRD §18-19). Até 08/09/2026 era um CARTAZ: o botão "Criar Agente de Cotação" apenas
// navegava para o construtor conversacional, e quem clicasse saía de lá com um agente `custom` sem
// ferramenta de cotação nenhuma — igual a qualquer outro, e sem saber cotar.
//
// Agora ela cria de verdade. O agente nasce com a instrução que a Autonom.ia mantém, o especialista
// de auto e a ferramenta de cotação já ligados. A montagem inteira mora no backend
// (`Insurance::QuoteAgent::Builder`), porque um agente montado a partir do que a tela mandar seria diferente a cada
// versão do frontend.
// #3518 — a corretora cria a Lia com o mesmo formulário do agente contratado (DadosDaCorretoraForm, numa gaveta): o
// nome do agente, o nome e a apresentação da corretora, o jeito de atender e o horário da equipe (os 7 dias). Criada,
// a tela leva quem pode à página dela já na escolha do canal (o resultado é ela atendendo, não o agente existir).
// Depois, "Corretora e equipe" (CotacaoNaPagina) mostra as escolhas, com "Alterar" (GavetaDaCotacao), igual à
// página da Lia. A recusa do servidor (422) volta ao campo que ele apontou (`erroDoContratado`).
const { t } = useI18n();
// Nome da instalação (Hub2You numa stack, Autonomia na outra): nenhuma marca fixa no texto.
const { installationName } = useBranding();
const brand = computed(() => ({ installationName: installationName.value }));
const router = useRouter();
const canManage = useCanManage('insurance_manage');
// #1525 — escolher o canal e abrir o agente é da página do agente, que pede a permissão de agentes (o mesmo
// gate da rota e da gaveta). Sem ela, a aba avisa a quem pedir em vez de levar a uma página sem a escolha.
const canManageAgents = useCanManage('autonomia_manage');

const PILLARS = ['COLLECT', 'QUOTE', 'EXPLAIN', 'HANDOFF'];

const agent = ref(null);
const loading = ref(true);
// A leitura falhou: a aba não sabe se a Lia existe, e não oferece "Criar" por engano.
const falhou = ref(false);
const criando = ref(false);
const saving = ref(false);
const erro = ref(null);
const formulario = ref(null);
// A parte aberta de "Corretora e equipe" (null = nenhuma gaveta).
const parte = ref(null);
// O 409: alguém da conta já tinha criado. O que a pessoa preencheu não foi usado, e a aba diz isso.
const jaExistia = ref(false);

// #1525 — o agente nasce parado e sem canal (como todo agente externo): a aba convida a escolher onde ele
// atende, e o botão leva à página do agente já na escolha de canal (o `:tab` channels, o fluxo da própria página).
// Com canal, "Abrir o agente" leva só à página.
const semCanal = computed(() => agent.value?.tem_onde_trabalhar === false);

const branchNames = computed(() =>
  (agent.value?.specialists || []).map(s => s.name).join(', ')
);

const load = async () => {
  loading.value = true;
  falhou.value = false;
  jaExistia.value = false;
  try {
    const { data } = await AutonomiaInsuranceAPI.getQuoteAgent();
    agent.value = data.payload;
  } catch (e) {
    agent.value = null;
    falhou.value = true;
  } finally {
    loading.value = false;
  }
};

onMounted(load);

// Sem canal, a página do agente abre já na escolha de canal; com canal, só a página.
const openAgent = () => {
  const params = semCanal.value
    ? { agentId: agent.value.id, tab: 'channels' }
    : { agentId: agent.value.id };
  router.push({ name: 'autonomia_agent_panel', params });
};

const abrirCriar = () => {
  erro.value = null;
  criando.value = true;
};

// Esc e o clique fora não fecham com o que a pessoa escreveu (o X continua fechando), nem enquanto cria.
const podeFechar = () => !saving.value && !formulario.value?.temMudanca();

const fecharCriar = () => {
  if (saving.value) return;
  criando.value = false;
};

// Criada, quem pode escolher o canal vai direto para lá; quem não pode fica na aba, que diz a quem pedir.
// O aviso diz que deu certo e o passo seguinte, porque a gaveta fecha e a tela muda.
const criada = payload => {
  agent.value = payload || null;
  emit('mudou', agent.value);
  criando.value = false;
  if (!agent.value) return;
  const nome = { name: agent.value.name };
  if (canManageAgents.value) {
    useAlert(t('INSURANCE.AGENT.CREATE.FEITO', nome));
    openAgent();
  } else {
    useAlert(t('INSURANCE.AGENT.CREATE.FEITO_SEM_CANAL', nome));
  }
};

// Já existia (o 409 traz a que existe, e não é erro de quem clicou): a aba mostra a que existe e avisa que o que a
// pessoa preencheu não foi usado, em vez de levá-la à página de outro agente como se fosse o dela.
const existia = payload => {
  agent.value = payload || null;
  emit('mudou', agent.value);
  criando.value = false;
  jaExistia.value = Boolean(agent.value);
};

const criar = async campos => {
  if (saving.value) return;
  saving.value = true;
  erro.value = null;
  try {
    const { data } = await AutonomiaInsuranceAPI.createQuoteAgent(campos);
    criada(data.payload);
  } catch (falha) {
    if (falha?.response?.status === 409) {
      existia(falha.response.data?.payload);
    } else {
      erro.value = erroDoContratado(t, falha);
    }
  } finally {
    saving.value = false;
  }
};

const goToAgents = () => {
  router.push({ name: 'autonomia_agents_index' });
};

// Alterou: o aviso do 409 ("o que você preencheu não foi usado") já não vale (#3574).
const alterado = payload => {
  if (payload) agent.value = payload;
  if (payload) emit('mudou', payload);
  jaExistia.value = false;
};
</script>

<template>
  <div class="flex flex-col gap-6 max-w-3xl">
    <section class="rounded-xl border border-n-weak bg-n-solid-1 px-5 py-5">
      <div class="flex items-start gap-4">
        <span
          class="flex items-center justify-center rounded-lg shrink-0 size-10 bg-n-iris-3 text-n-iris-11"
        >
          <span class="i-lucide-bot size-5" />
        </span>
        <div class="flex flex-col gap-2 min-w-0">
          <h2 class="text-sm font-medium text-n-slate-12">
            {{ t('INSURANCE.AGENT.TITLE') }}
          </h2>
          <p class="text-sm text-n-slate-11">
            {{ t('INSURANCE.AGENT.DESCRIPTION', brand) }}
          </p>
        </div>
      </div>

      <!-- Depois de criada, o status e "Corretora e equipe" vêm primeiro: a apresentação do produto sai. -->
      <ul v-if="!agent" class="grid gap-3 mt-5 sm:grid-cols-2">
        <li
          v-for="key in PILLARS"
          :key="key"
          class="flex items-start gap-2 px-3 py-2 rounded-lg bg-n-alpha-1 text-sm"
        >
          <span class="i-lucide-check size-4 mt-0.5 text-n-teal-11 shrink-0" />
          <span class="text-n-slate-12">
            {{ t(`INSURANCE.AGENT.PILLARS.${key}`) }}
          </span>
        </li>
      </ul>

      <p v-if="!agent" class="mt-5 text-xs text-n-slate-11">
        {{ t('INSURANCE.AGENT.LOCKED_NOTE', brand) }}
      </p>

      <p
        v-if="loading"
        data-carregando
        role="status"
        class="mt-5 text-sm text-n-slate-11"
      >
        {{ t('INSURANCE.AGENT.LOADING') }}
      </p>
      <div
        v-else-if="falhou"
        data-leitura-falhou
        role="alert"
        class="flex flex-wrap items-center gap-3 mt-5"
      >
        <p class="m-0 text-sm text-n-slate-12">
          {{ t('INSURANCE.AGENT.LOAD_FAILED') }}
        </p>
        <NextButton
          faded
          slate
          icon="i-lucide-refresh-cw"
          :label="t('INSURANCE.AGENT.ACTIONS.RETRY')"
          @click="load"
        />
      </div>

      <p
        v-if="jaExistia && agent"
        data-ja-existia
        role="status"
        class="mt-5 text-sm text-n-slate-12"
      >
        {{ t('INSURANCE.AGENT.ALREADY_EXISTED', { name: agent.name }) }}
      </p>

      <!-- Já existe: um por conta, e a tela mostra qual é em vez de oferecer criar de novo. -->
      <div
        v-if="!loading && agent"
        data-agente-existe
        class="flex flex-col gap-2 mt-5 px-4 py-3 rounded-lg bg-n-teal-2 border border-n-teal-5"
      >
        <div class="flex items-center gap-2">
          <span class="i-lucide-circle-check size-4 text-n-teal-11 shrink-0" />
          <span class="text-sm font-medium text-n-slate-12">
            {{ t('INSURANCE.AGENT.EXISTING.TITLE', { name: agent.name }) }}
          </span>
        </div>
        <p v-if="branchNames" class="text-sm text-n-slate-11">
          {{ t('INSURANCE.AGENT.EXISTING.BRANCHES', { ramos: branchNames }) }}
        </p>
        <p
          v-if="semCanal && canManageAgents"
          data-sem-canal
          class="text-sm text-n-slate-12"
        >
          {{ t('INSURANCE.AGENT.EXISTING.NO_CHANNEL', { name: agent.name }) }}
        </p>
        <p
          v-if="semCanal && !canManageAgents"
          data-pedir-canal
          class="text-sm text-n-slate-12"
        >
          {{ t('INSURANCE.AGENT.EXISTING.ASK_ADMIN', { name: agent.name }) }}
        </p>
      </div>

      <p
        v-if="!loading && !falhou && !agent && !canManage"
        data-sem-permissao
        class="mt-5 text-sm text-n-slate-12"
      >
        {{ t('INSURANCE.AGENT.NO_PERMISSION') }}
      </p>

      <div
        v-if="!loading && !falhou"
        class="flex flex-wrap items-center gap-2 mt-5"
      >
        <NextButton
          v-if="!agent && canManage"
          data-criar-lia
          solid
          blue
          icon="i-lucide-sparkles"
          :label="t('INSURANCE.AGENT.ACTIONS.CREATE')"
          @click="abrirCriar"
        />
        <NextButton
          v-else-if="agent && canManageAgents"
          solid
          blue
          :icon="semCanal ? 'i-lucide-radio' : 'i-lucide-external-link'"
          :label="
            semCanal
              ? t('INSURANCE.AGENT.ACTIONS.CHOOSE_CHANNEL', {
                  name: agent.name,
                })
              : t('INSURANCE.AGENT.ACTIONS.OPEN_AGENT')
          "
          @click="openAgent"
        />
        <NextButton
          faded
          slate
          icon="i-lucide-list"
          :label="t('INSURANCE.AGENT.ACTIONS.OPEN_AGENTS')"
          @click="goToAgents"
        />
      </div>
    </section>

    <!-- #3518: o que a corretora escolheu, com "Alterar" em cada linha (o mesmo bloco da página da Lia). -->
    <CotacaoNaPagina
      v-if="!loading && agent && agent.cotacao"
      :cotacao="agent.cotacao"
      :nome="agent.name"
      :pode-gerenciar="canManage"
      @alterar="parte = $event"
    />

    <GavetaDaCotacao
      v-if="parte && agent"
      :key="parte"
      :cotacao="agent.cotacao"
      :nome="agent.name"
      :parte="parte"
      @fechar="parte = null"
      @atualizado="alterado"
    />

    <AgenteGaveta
      v-if="criando"
      :titulo="t('INSURANCE.AGENT.CREATE.TITULO')"
      :pode-fechar="podeFechar"
      @fechar="fecharCriar"
    >
      <DadosDaCorretoraForm
        ref="formulario"
        modo="contratar"
        :inicial="{ nomeAgente: t('INSURANCE.AGENT.CREATE.NOME_SUGERIDO') }"
        :passo="t('INSURANCE.AGENT.CREATE.PASSO')"
        :acao="t('INSURANCE.AGENT.CREATE.ENVIAR')"
        :ocupado="saving"
        :erro="erro"
        @enviar="criar"
      />
      <template #rodape>
        <AgenteBotao
          data-criar-enviar
          tamanho="xl"
          bloco
          :carregando="saving"
          :rotulo-carregando="t('INSURANCE.AGENT.CREATE.ENVIANDO')"
          @click="formulario?.enviar()"
        >
          {{ t('INSURANCE.AGENT.CREATE.ENVIAR') }}
        </AgenteBotao>
      </template>
    </AgenteGaveta>
  </div>
</template>
