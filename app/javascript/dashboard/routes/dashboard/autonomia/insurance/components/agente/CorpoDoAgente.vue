<script setup>
import { nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useCanManage } from 'dashboard/composables/useCanManage';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import CotacaoNaPagina from '../../../agentes/components/pagina/CotacaoNaPagina.vue';
import GavetaDaCotacao from '../../../agentes/components/pagina/GavetaDaCotacao.vue';
import InsuranceAgentTab from '../InsuranceAgentTab.vue';
import CriarOAgente from './CriarOAgente.vue';
import SemAgente from './SemAgente.vue';
import { useAgenteDaCotacao } from './useAgenteDaCotacao';

// #3704 PR 1 — o corpo da aba Agente de Cotação no desenho novo, para o agente que está cotando: como ele está indo
// (onde atende e as cotações dos últimos 30 dias), o que ele cota e como ele atende, com "Alterar" em cada parte.
// Sem agente (PR 2): o que ele faz, os três passos e a gaveta de criar. Os outros estados (sem canal, pausado, sem
// produto) ganham tela nos PRs seguintes; até lá, a aba antiga os mostra aqui dentro, para nada ficar sem caminho.
const { t, te } = useI18n();
const router = useRouter();
const NS = 'INSURANCE.AGENTE_NOVO';
const canManage = useCanManage('insurance_manage');
// Escolher o canal, pausar e ver as conversas são da página do agente, que pede a permissão de agentes.
const canManageAgents = useCanManage('autonomia_manage');

const {
  agente,
  estado,
  nome,
  produtos,
  canal,
  cotacoes,
  cotacoesFalhou,
  jaExistia,
  criando,
  trocar,
} = useAgenteDaCotacao();

// O nome curto do ramo, o mesmo da aba Conexão ("Automóvel"): o especialista `cotacao_auto` é o ramo `auto`. Sem
// rótulo conhecido, o nome que o servidor manda.
const rotuloDoProduto = produto => {
  const slug = String(produto.slug || '');
  const ramo = slug.startsWith('cotacao_')
    ? slug.slice('cotacao_'.length)
    : slug;
  const chave = `INSURANCE.PRODUCTS.${ramo.toUpperCase()}`;
  return ramo && te(chave) ? t(chave) : produto.name;
};

// A parte aberta de "Como o agente atende" (null = nenhuma gaveta) e se algo foi salvo enquanto ela esteve aberta.
const parte = ref(null);
const salvou = ref(false);

const abrirParte = qual => {
  salvou.value = false;
  parte.value = qual;
};

// `relido`: a gaveta só releu o agente depois de uma recusa, e nada foi salvo.
const alterado = (payload, { relido = false } = {}) => {
  trocar(payload);
  if (!relido) salvou.value = true;
};

// A gaveta fecha sozinha ao salvar (e a das perguntas salva a cada marca): o aviso sai uma vez, quando ela fecha.
// O 409 fecha a gaveta, e o botão que a abriu some com o topo de "sem agente": o foco vai para o aviso, que diz o que
// aconteceu.
const avisoJaExistia = ref(null);
watch(jaExistia, existia => {
  if (existia) nextTick(() => avisoJaExistia.value?.focus());
});

const fecharParte = () => {
  parte.value = null;
  if (salvou.value) useAlert(t(`${NS}.SALVO`, { agente: nome.value }));
  salvou.value = false;
};

// Até a gaveta "Onde e quando" chegar a esta aba (PR 3 da #3704), mudar o canal é na página do agente.
const mudarOndeAtende = () => {
  router.push({
    name: 'autonomia_agent_panel',
    params: { agentId: agente.value.id, tab: 'channels' },
  });
};

const abrirPagina = () => {
  router.push({
    name: 'autonomia_agent_panel',
    params: { agentId: agente.value.id },
  });
};

const CARTAO =
  'flex flex-col gap-4 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6';
const QUADRO =
  'flex flex-col gap-1 p-4 rounded-xl ring-1 ring-inset ring-n-weak dark:ring-n-slate-6';
</script>

<template>
  <div v-if="estado === 'carregando'" data-corpo-carregando :class="CARTAO">
    <p class="m-0 text-sm text-n-slate-11">{{ t(`${NS}.CARREGANDO`) }}</p>
    <span
      v-for="largura in ['w-2/3', 'w-1/2', 'w-3/5']"
      :key="largura"
      aria-hidden="true"
      class="block h-3 rounded-full bg-n-alpha-2 animate-pulse"
      :class="largura"
    />
  </div>

  <!-- A leitura falhou: o problema e o passo estão no topo; aqui não há nada a mostrar. -->
  <template v-else-if="estado === 'falhou'" />

  <SemAgente v-else-if="estado === 'sem-agente'" />

  <!-- O 409 da criação: a aba mostra o agente que já existia, com o aviso em cima (decisão 2). -->
  <div
    v-if="jaExistia && agente"
    ref="avisoJaExistia"
    data-ja-existia
    role="status"
    tabindex="-1"
    class="flex items-start gap-3 p-4 outline-none rounded-2xl bg-n-blue-2 ring-1 ring-inset ring-n-blue-6 focus-visible:ring-2 focus-visible:ring-n-blue-9"
  >
    <span
      aria-hidden="true"
      class="flex items-center justify-center rounded-full shrink-0 size-7 bg-n-blue-9 text-white"
    >
      <span class="i-lucide-info size-4" />
    </span>
    <div class="flex flex-col gap-1 min-w-0">
      <p class="m-0 text-base font-semibold text-n-slate-12">
        {{ t(`${NS}.JA_EXISTIA.TITULO`, { agente: nome }) }}
      </p>
      <p class="m-0 text-sm text-n-slate-12">
        {{ t(`${NS}.JA_EXISTIA.TEXTO`) }}
      </p>
    </div>
  </div>

  <InsuranceAgentTab v-if="estado === 'outro'" @mudou="trocar" />

  <div
    v-else-if="estado === 'cotando'"
    data-corpo-cotando
    class="flex flex-col gap-6"
  >
    <section
      data-como-esta-indo
      aria-labelledby="como-esta-indo-titulo"
      :class="CARTAO"
    >
      <h2
        id="como-esta-indo-titulo"
        class="m-0 text-lg font-semibold text-n-slate-12"
      >
        {{ t(`${NS}.INDO.TITULO`, { agente: nome }) }}
      </h2>
      <div class="grid gap-3 md:grid-cols-2">
        <div data-onde-atende :class="QUADRO">
          <span class="text-sm font-medium text-n-slate-11">
            {{ t(`${NS}.INDO.ONDE`) }}
          </span>
          <span class="text-lg font-semibold text-n-slate-12">
            {{ canal || t(`${NS}.INDO.NUM_CANAL`) }}
          </span>
          <span class="text-sm text-n-slate-11">
            {{ t(`${NS}.INDO.ONDE_TEXTO`, { agente: nome }) }}
          </span>
          <AgenteBotao
            v-if="canManageAgents"
            data-mudar-onde-atende
            variante="contorno"
            class="self-start mt-2"
            @click="mudarOndeAtende"
          >
            {{ t(`${NS}.INDO.MUDAR`) }}
          </AgenteBotao>
        </div>
        <div data-cotacoes :class="QUADRO">
          <span class="text-sm font-medium text-n-slate-11">
            {{ t(`${NS}.INDO.PERIODO`) }}
          </span>
          <template v-if="cotacoesFalhou">
            <span class="text-lg font-semibold text-n-slate-12">
              {{ t(`${NS}.INDO.SEM_LEITURA`) }}
            </span>
            <span class="text-sm text-n-slate-11">
              {{ t(`${NS}.INDO.SEM_LEITURA_TEXTO`, { agente: nome }) }}
            </span>
          </template>
          <span
            v-else-if="cotacoes === null"
            data-cotacoes-carregando
            aria-hidden="true"
            class="block w-32 h-5 my-1 rounded-full bg-n-alpha-2 animate-pulse"
          />
          <template v-else-if="cotacoes">
            <span class="text-lg font-semibold text-n-slate-12">
              {{ t(`${NS}.INDO.COTACOES`, { n: cotacoes }, cotacoes) }}
            </span>
            <span class="text-sm text-n-slate-11">
              {{ t(`${NS}.INDO.COTACOES_TEXTO`) }}
            </span>
          </template>
          <template v-else>
            <span class="text-lg font-semibold text-n-slate-12">
              {{ t(`${NS}.INDO.NENHUMA`) }}
            </span>
            <span class="text-sm text-n-slate-11">
              {{
                canal
                  ? t(`${NS}.INDO.NENHUMA_TEXTO`, { canal })
                  : t(`${NS}.INDO.NENHUMA_TEXTO_GERAL`)
              }}
            </span>
          </template>
        </div>
      </div>
    </section>

    <section
      data-o-que-cota
      aria-labelledby="o-que-cota-titulo"
      :class="CARTAO"
    >
      <div class="flex flex-col gap-1">
        <h2
          id="o-que-cota-titulo"
          class="m-0 text-lg font-semibold text-n-slate-12"
        >
          {{ t(`${NS}.COTA.TITULO`, { agente: nome }) }}
        </h2>
        <p class="m-0 text-sm text-n-slate-11">
          {{ t(`${NS}.COTA.TEXTO`) }}
        </p>
      </div>
      <ul class="flex flex-wrap gap-2 p-0 m-0 list-none">
        <li
          v-for="produto in produtos"
          :key="produto.slug"
          class="inline-flex items-center gap-1.5 px-3 py-1.5 text-sm font-medium rounded-lg bg-n-teal-2 dark:bg-n-teal-3 text-n-teal-12"
        >
          <span class="i-lucide-check size-4 shrink-0" aria-hidden="true" />
          {{ rotuloDoProduto(produto) }}
        </li>
      </ul>
      <p data-outros-produtos class="m-0 text-sm text-n-slate-11">
        {{ t(`${NS}.COTA.OUTROS`, { agente: nome }) }}
      </p>
    </section>

    <CotacaoNaPagina
      v-if="agente.cotacao"
      :cotacao="agente.cotacao"
      :nome="nome"
      :titulo="t(`${NS}.ATENDE.TITULO`, { agente: nome })"
      :texto="t(`${NS}.ATENDE.TEXTO`, { agente: nome })"
      :pode-gerenciar="canManage"
      @alterar="abrirParte"
    />

    <div
      v-if="canManageAgents"
      data-rodape-do-agente
      class="flex flex-wrap items-center gap-3"
    >
      <span class="text-sm text-n-slate-11">
        {{ t(`${NS}.RODAPE.TEXTO`, { agente: nome }) }}
      </span>
      <AgenteBotao data-abrir-pagina variante="contorno" @click="abrirPagina">
        {{ t(`${NS}.RODAPE.ABRIR`, { agente: nome }) }}
      </AgenteBotao>
    </div>

    <GavetaDaCotacao
      v-if="parte"
      :key="parte"
      :cotacao="agente.cotacao"
      :nome="nome"
      :parte="parte"
      @fechar="fecharParte"
      @atualizado="alterado"
    />
  </div>

  <CriarOAgente v-if="criando" />
</template>
