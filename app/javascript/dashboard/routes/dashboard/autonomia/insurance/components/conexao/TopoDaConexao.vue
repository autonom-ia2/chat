<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useCanManage } from 'dashboard/composables/useCanManage';
import TopoDaCotacao from '../casca/TopoDaCotacao.vue';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import { useConexaoDaCotacao } from './useConexaoDaCotacao';

// #3703 PR 1 — o topo da página Cotação quando a aba é a Conexão com o Aggilizador. A frase fala do objetivo: o
// Agente de Cotação cotando para o cliente, não só a conexão (decisão 4). Quando falta um passo para isso (criar o
// agente, escolher onde ele atende), o passo vem no destaque, com o botão que resolve. Quando a leitura falha, o
// problema vem aqui, com "Abrir de novo" e, na segunda vez, o suporte.
// Nas telas que este PR ainda não desenhou (`antiga`), o topo fica com a frase neutra da casca.
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const NS = 'INSURANCE.CONEXAO_NOVA';
const canManage = useCanManage('insurance_manage');
// Escolher o canal do agente é na página dele, que pede a permissão de agentes.
const canManageAgents = useCanManage('autonomia_manage');

const {
  conexao,
  agente,
  falhas,
  produtosDoAgente,
  situacaoDoAgente,
  telaPara,
  carregar,
} = useConexaoDaCotacao();

const tela = computed(() => telaPara(canManage.value));
// O nome que a conta deu ao agente; sem nome, "o Agente de Cotação". Nenhum texto fixa um nome.
const nome = computed(
  () => agente.value?.name?.trim() || t('INSURANCE.AGENTE_NOVO.SEM_NOME')
);

const frase = computed(() => {
  switch (tela.value) {
    case 'nao_abriu':
      return t(`${NS}.TOPO.NAO_ABRIU`);
    case 'primeira':
      return t(`${NS}.TOPO.PRIMEIRA`);
    case 'conectando':
      return t(`${NS}.TOPO.CONECTANDO`);
    case 'pronta': {
      const n = produtosDoAgente.value.length;
      if (situacaoDoAgente.value === 'cotando') {
        return t(`${NS}.TOPO.COTANDO`, { agente: nome.value, n }, n);
      }
      // Sem agente não há como saber quais produtos ele vai cotar: a frase não inventa número.
      return n ? t(`${NS}.TOPO.PRONTA_EM`, { n }, n) : t(`${NS}.TOPO.PRONTA`);
    }
    default:
      return t('INSURANCE.CASCA.CONEXAO_FRASE');
  }
});

const linha = computed(() => {
  if (tela.value === 'primeira') return [t(`${NS}.TOPO.PRIMEIRA_APOIO`)];
  // Na `antiga` também: o topo fica com a mesma altura do topo do Agente, e as abas não pulam ao trocar.
  if (['conectando', 'pronta', 'antiga'].includes(tela.value)) {
    return [
      conexao.value?.external_account_label,
      conexao.value?.username_hint,
    ];
  }
  return [];
});

const selo = computed(() => {
  if (tela.value === 'conectando') {
    return { texto: t(`${NS}.SELO.CONECTANDO`), tom: 'neutro' };
  }
  if (tela.value !== 'pronta') return null;
  return situacaoDoAgente.value === 'cotando'
    ? { texto: t(`${NS}.SELO.COTANDO`), tom: 'ok' }
    : { texto: t(`${NS}.SELO.PRONTO`), tom: 'ok' };
});

// O passo que falta para o agente cotar, com a conexão pronta.
const irParaOAgente = () =>
  router.push({
    name: 'autonomia_insurance_agent',
    query: { aba: 'agente' },
  });
const escolherCanal = () =>
  router.push({
    name: 'autonomia_agent_panel',
    params: { agentId: agente.value.id, tab: 'channels' },
  });

const passo = computed(() => {
  if (tela.value !== 'pronta') return null;
  const agenteNome = { agente: nome.value };
  switch (situacaoDoAgente.value) {
    case 'sem_agente':
      return {
        chave: 'sem-agente',
        titulo: t(`${NS}.PASSO.SEM_AGENTE.TITULO`),
        texto: t(`${NS}.PASSO.SEM_AGENTE.TEXTO`),
        botao: canManage.value
          ? t(`${NS}.PASSO.SEM_AGENTE.CRIAR`)
          : t(`${NS}.PASSO.VER_AGENTE`),
        acao: irParaOAgente,
      };
    case 'sem_canal':
      return {
        chave: 'sem-canal',
        titulo: t(`${NS}.PASSO.SEM_CANAL.TITULO`, agenteNome),
        texto: t(`${NS}.PASSO.SEM_CANAL.TEXTO`, agenteNome),
        botao: canManageAgents.value
          ? t(`${NS}.PASSO.SEM_CANAL.ESCOLHER`, agenteNome)
          : t(`${NS}.PASSO.VER_AGENTE`),
        acao: canManageAgents.value ? escolherCanal : irParaOAgente,
      };
    case 'pausado':
      return {
        chave: 'pausado',
        titulo: t(`${NS}.PASSO.PAUSADO.TITULO`, agenteNome),
        texto: t(`${NS}.PASSO.PAUSADO.TEXTO`),
        botao: t(`${NS}.PASSO.VER_AGENTE`),
        acao: irParaOAgente,
      };
    default:
      return null;
  }
});
</script>

<template>
  <TopoDaCotacao
    data-topo-da-conexao
    :data-tela="tela"
    :contexto="t('INSURANCE.CASCA.CONTEXTO')"
    :frase="frase"
    :linha="linha"
    :selo="selo"
    :carregando="tela === 'carregando' ? t(`${NS}.CARREGANDO`) : ''"
  >
    <template v-if="$slots.plano" #plano>
      <slot name="plano" />
    </template>
    <template v-if="tela === 'nao_abriu'" #destaque>
      <div
        data-nao-abriu
        role="alert"
        class="flex items-start gap-4 p-5 shadow-sm rounded-2xl bg-n-solid-1 text-n-slate-12"
      >
        <span
          aria-hidden="true"
          class="flex items-center justify-center rounded-xl shrink-0 size-10 bg-n-amber-3 text-n-amber-11"
        >
          <span class="i-lucide-triangle-alert size-5" />
        </span>
        <div class="flex flex-col gap-2 min-w-0">
          <p class="m-0 text-base font-semibold">
            {{ t(`${NS}.NAO_ABRIU.TITULO`) }}
          </p>
          <p class="m-0 text-sm text-n-slate-11">
            {{ t(`${NS}.NAO_ABRIU.TEXTO`) }}
          </p>
          <div class="mt-1">
            <AgenteBotao data-abrir-de-novo tamanho="lg" @click="carregar">
              {{ t(`${NS}.NAO_ABRIU.ABRIR_DE_NOVO`) }}
            </AgenteBotao>
          </div>
          <p
            v-if="falhas > 1"
            data-nao-abriu-de-novo
            class="m-0 mt-1 text-sm text-n-slate-11"
          >
            {{ t(`${NS}.NAO_ABRIU.DE_NOVO`) }}
            <router-link
              data-pedir-ajuda
              class="font-medium underline text-n-blue-11 underline-offset-2"
              :to="{
                name: 'central_de_ajuda',
                params: { accountId: route.params.accountId },
              }"
            >
              {{ t(`${NS}.NAO_ABRIU.AJUDA`) }}
            </router-link>
          </p>
        </div>
      </div>
    </template>
    <template v-else-if="passo" #destaque>
      <div
        data-passo-do-agente
        :data-passo="passo.chave"
        class="flex flex-col gap-4 p-5 shadow-sm sm:flex-row sm:items-start rounded-2xl bg-n-solid-1 text-n-slate-12"
      >
        <span
          aria-hidden="true"
          class="flex items-center justify-center rounded-xl shrink-0 size-10 bg-n-blue-3 text-n-blue-11"
        >
          <span class="i-lucide-arrow-right size-5 rtl:rotate-180" />
        </span>
        <div class="flex flex-col gap-2 min-w-0">
          <p class="m-0 text-base font-semibold">{{ passo.titulo }}</p>
          <p class="m-0 text-sm text-n-slate-11">{{ passo.texto }}</p>
          <div class="mt-1">
            <AgenteBotao data-passo-botao tamanho="lg" @click="passo.acao">
              {{ passo.botao }}
            </AgenteBotao>
          </div>
        </div>
      </div>
    </template>
  </TopoDaCotacao>
</template>
