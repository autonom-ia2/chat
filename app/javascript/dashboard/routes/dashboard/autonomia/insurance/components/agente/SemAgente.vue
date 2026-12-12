<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useCanManage } from 'dashboard/composables/useCanManage';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import { CONNECTION_STATES } from '../../insuranceContract';
import { useAgenteDaCotacao } from './useAgenteDaCotacao';
import { useCriarOAgente } from './useCriarOAgente';
import CriarOAgente from './CriarOAgente.vue';

// #3704 PR 2 — o corpo da aba quando a conta ainda não tem o Agente de Cotação: o que ele faz e os três passos até
// ele cotar com o cliente (conectar o Aggilizador, criar, escolher onde atende). Cada passo lê o estado real; o passo
// principal (criar) está no topo (TopoSemAgente), e a gaveta de criar mora aqui. Criar não exige a conexão; a lista
// segue o estado: o que está feito primeiro, depois o passo de agora (criar), depois o que falta. Assim o "1" da lista é
// sempre o que já está feito ou o mesmo passo do topo.
const { t } = useI18n();
const router = useRouter();
const NS = 'INSURANCE.AGENTE_CRIAR';
const canManage = useCanManage('insurance_manage');
const { conexao } = useAgenteDaCotacao();
const { criando } = useCriarOAgente();

const FAZ = [
  { chave: 'CONVERSA', icone: 'i-lucide-message-circle' },
  { chave: 'COTA', icone: 'i-lucide-badge-dollar-sign' },
  { chave: 'EXPLICA', icone: 'i-lucide-book-open' },
  { chave: 'PASSA', icone: 'i-lucide-users' },
];

const conectado = computed(() => conexao.value === CONNECTION_STATES.READY);
// Sem conexão começada (`not_configured`), quem pode vê "Conectar"; com ela no meio do caminho, sem leitura (null) ou
// para quem só vê, "Ver a conexão": a aba Conexão diz o estado real.
const rotuloDaConexao = computed(() =>
  canManage.value && conexao.value === CONNECTION_STATES.NOT_CONFIGURED
    ? t(`${NS}.PASSOS.CONECTAR`)
    : t(`${NS}.PASSOS.VER_CONEXAO`)
);
const irParaAConexao = () =>
  router.push({
    name: 'autonomia_insurance_connections',
    query: { aba: 'conexao' },
  });

const ORDEM = { feito: 0, agora: 1, falta: 2 };
const passos = computed(() =>
  [
    {
      chave: 'conexao',
      estado: conectado.value ? 'feito' : 'falta',
      titulo: conectado.value
        ? t(`${NS}.PASSOS.CONECTADO`)
        : t(`${NS}.PASSOS.CONECTAR_TITULO`),
      texto: t(`${NS}.PASSOS.CONECTAR_TEXTO`),
    },
    {
      chave: 'criar',
      estado: 'agora',
      titulo: canManage.value
        ? t(`${NS}.PASSOS.CRIAR_TITULO`)
        : t(`${NS}.PASSOS.CRIAR_TITULO_SO_VE`),
      texto: canManage.value
        ? t(`${NS}.PASSOS.CRIAR_TEXTO`)
        : t(`${NS}.PASSOS.CRIAR_TEXTO_SO_VE`),
    },
    {
      chave: 'canal',
      estado: 'falta',
      titulo: t(`${NS}.PASSOS.CANAL_TITULO`),
      texto: t(`${NS}.PASSOS.CANAL_TEXTO`),
    },
  ].sort((a, b) => ORDEM[a.estado] - ORDEM[b.estado])
);

const BOLA = {
  feito: 'bg-n-teal-9 text-white',
  agora: 'bg-n-blue-9 text-white',
  falta: 'bg-n-alpha-2 text-n-slate-11',
};

const CARTAO =
  'flex flex-col gap-4 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6';
</script>

<template>
  <div data-corpo-sem-agente class="grid gap-6 lg:grid-cols-2 lg:items-start">
    <section
      data-o-que-faz
      aria-labelledby="sem-agente-faz-titulo"
      :class="CARTAO"
    >
      <div class="flex flex-col gap-1">
        <h2
          id="sem-agente-faz-titulo"
          class="m-0 text-lg font-semibold text-n-slate-12"
        >
          {{ t(`${NS}.FAZ.TITULO`) }}
        </h2>
        <p class="m-0 text-sm text-n-slate-11">
          {{ canManage ? t(`${NS}.FAZ.TEXTO`) : t(`${NS}.FAZ.TEXTO_SO_VE`) }}
        </p>
      </div>
      <ul class="flex flex-col gap-4 p-0 m-0 list-none">
        <li
          v-for="item in FAZ"
          :key="item.chave"
          class="flex items-start gap-3"
        >
          <span
            aria-hidden="true"
            class="flex items-center justify-center rounded-xl shrink-0 size-10 bg-n-blue-3 text-n-blue-11"
          >
            <span :class="item.icone" class="size-5" />
          </span>
          <div class="flex flex-col min-w-0">
            <span class="text-base font-semibold text-n-slate-12">
              {{ t(`${NS}.FAZ.${item.chave}.TITULO`) }}
            </span>
            <span class="text-sm text-n-slate-11">
              {{ t(`${NS}.FAZ.${item.chave}.TEXTO`) }}
            </span>
          </div>
        </li>
      </ul>
      <p class="m-0 text-sm text-n-slate-11">{{ t(`${NS}.FAZ.MANTEMOS`) }}</p>
    </section>

    <section
      data-tres-passos
      aria-labelledby="sem-agente-passos-titulo"
      :class="CARTAO"
    >
      <div class="flex flex-col gap-1">
        <h2
          id="sem-agente-passos-titulo"
          class="m-0 text-lg font-semibold text-n-slate-12"
        >
          {{ t(`${NS}.PASSOS.TITULO`) }}
        </h2>
        <p class="m-0 text-sm text-n-slate-11">{{ t(`${NS}.PASSOS.SUB`) }}</p>
      </div>
      <ol
        class="flex flex-col p-0 m-0 overflow-hidden list-none rounded-xl ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
      >
        <li
          v-for="(passo, i) in passos"
          :key="passo.chave"
          :data-passo="passo.chave"
          :data-estado="passo.estado"
          class="flex flex-wrap items-center gap-3 px-4 py-4 sm:flex-nowrap"
          :class="[
            i > 0 ? 'border-t border-n-weak dark:border-n-slate-6' : '',
            passo.estado === 'agora' ? 'bg-n-blue-2' : '',
          ]"
        >
          <span
            aria-hidden="true"
            class="flex items-center justify-center text-sm font-bold rounded-full shrink-0 size-8"
            :class="BOLA[passo.estado]"
          >
            <span
              v-if="passo.estado === 'feito'"
              class="i-lucide-check size-4"
            />
            <template v-else>{{ i + 1 }}</template>
          </span>
          <div class="flex flex-col flex-1 min-w-0">
            <span class="text-base font-semibold text-n-slate-12">
              <span class="sr-only">
                {{ t(`${NS}.PASSOS.ESTADO.${passo.estado.toUpperCase()}`) }}
              </span>
              {{ passo.titulo }}
            </span>
            <span class="text-sm text-n-slate-11">{{ passo.texto }}</span>
          </div>
          <AgenteBotao
            v-if="passo.chave === 'conexao' && !conectado"
            data-ir-para-conexao
            variante="contorno"
            tamanho="lg"
            @click="irParaAConexao"
          >
            {{ rotuloDaConexao }}
          </AgenteBotao>
        </li>
      </ol>
    </section>
    <CriarOAgente v-if="criando" />
  </div>
</template>
