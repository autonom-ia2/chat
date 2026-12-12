<script setup>
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useCanManage } from 'dashboard/composables/useCanManage';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import TopoDaCotacao from '../casca/TopoDaCotacao.vue';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import { useAgenteDaCotacao } from './useAgenteDaCotacao';

// #3704 — o topo da página Cotação quando a aba é o Agente de Cotação: o estado do agente numa frase, a corretora e o
// selo. Onde ele atende fica no quadro logo abaixo, com o botão para mudar (sem repetir aqui). Quando a leitura falha, o problema vem no topo, com o passo que resolve (abrir de novo; na
// segunda vez, o suporte).
const { t } = useI18n();
const route = useRoute();
const NS = 'INSURANCE.AGENTE_NOVO';
const { agente, nome, estado, falhas, tentando, produtos, criando, carregar } =
  useAgenteDaCotacao();
// Criar o agente segue a permissão da Cotação (decisão 6); quem só vê ganha o recado para quem administra.
const canManage = useCanManage('insurance_manage');
const semAgente = computed(() => estado.value === 'sem-agente');

const corretora = computed(
  () => agente.value?.cotacao?.nome_corretora?.trim() || ''
);

const frase = computed(() => {
  if (estado.value === 'falhou') return t(`${NS}.TOPO.NAO_ABRIU`);
  if (semAgente.value) {
    return canManage.value
      ? t(`${NS}.TOPO.SEM_AGENTE`)
      : t(`${NS}.TOPO.SEM_AGENTE_SO_VE`);
  }
  if (estado.value === 'cotando') {
    const n = produtos.value.length;
    return t(`${NS}.TOPO.COTANDO`, { agente: nome.value, n }, n);
  }
  return t(`${NS}.TOPO.TITULO`);
});

const linha = computed(() => {
  if (semAgente.value) return [t(`${NS}.TOPO.SEM_AGENTE_APOIO`)];
  return corretora.value ? [corretora.value] : [];
});
const selo = computed(() => {
  if (estado.value === 'cotando')
    return { texto: t(`${NS}.SELO.COTANDO`), tom: 'ok' };
  if (semAgente.value) return { texto: t(`${NS}.SELO.CRIAR`), tom: 'neutro' };
  return null;
});

const abrirCriar = () => {
  criando.value = true;
};

// Quem só vê copia o recado para quem administra. "Copiado" só depois de a cópia dar certo; se falhar, o recado fica
// selecionado para copiar à mão.
const recado = ref(null);
const copiou = ref(null);
const copiarRecado = async () => {
  try {
    await copyTextToClipboard(t(`${NS}.SO_VE.RECADO`));
    copiou.value = 'sim';
  } catch (e) {
    copiou.value = 'nao';
    const selecao = window.getSelection?.();
    if (selecao && recado.value) {
      const trecho = document.createRange();
      trecho.selectNodeContents(recado.value);
      selecao.removeAllRanges();
      selecao.addRange(trecho);
    }
  }
};

// Abriu depois de uma falha: o foco vai para a frase do topo, que diz o que a tela mostra agora.
const topo = ref(null);
watch(estado, (agora, antes) => {
  if (antes !== 'falhou' || agora === 'falhou') return;
  nextTick(() => topo.value?.$el?.querySelector('h1')?.focus());
});
</script>

<template>
  <TopoDaCotacao
    ref="topo"
    data-topo-do-agente
    :contexto="t('INSURANCE.CASCA.CONTEXTO')"
    :frase="frase"
    :linha="linha"
    :selo="selo"
    :carregando="estado === 'carregando' ? t(`${NS}.CARREGANDO`) : ''"
  >
    <template v-if="$slots.plano" #plano>
      <slot name="plano" />
    </template>
    <template v-if="estado === 'falhou'" #destaque>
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
            <AgenteBotao
              data-abrir-de-novo
              tamanho="lg"
              :carregando="tentando"
              :rotulo-carregando="t(`${NS}.NAO_ABRIU.ABRINDO`)"
              @click="carregar"
            >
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
    <template v-else-if="semAgente" #destaque>
      <div
        data-sem-agente
        class="flex items-start gap-4 p-5 shadow-sm rounded-2xl bg-n-solid-1 text-n-slate-12"
      >
        <span
          aria-hidden="true"
          class="flex items-center justify-center rounded-xl shrink-0 size-10 bg-n-blue-3 text-n-blue-11"
        >
          <span class="i-lucide-arrow-right size-5" />
        </span>
        <div v-if="canManage" class="flex flex-col gap-2 min-w-0">
          <p class="m-0 text-base font-semibold">
            {{ t(`${NS}.SEM_AGENTE.TITULO`) }}
          </p>
          <p class="m-0 text-sm text-n-slate-11">
            {{ t(`${NS}.SEM_AGENTE.TEXTO`) }}
          </p>
          <div class="mt-1">
            <AgenteBotao data-criar-agente tamanho="lg" @click="abrirCriar">
              {{ t(`${NS}.SEM_AGENTE.CRIAR`) }}
            </AgenteBotao>
          </div>
        </div>
        <div v-else data-so-ve class="flex flex-col gap-2 min-w-0">
          <p class="m-0 text-base font-semibold">
            {{ t(`${NS}.SO_VE.TITULO`) }}
          </p>
          <p class="m-0 text-sm text-n-slate-11">
            {{ t(`${NS}.SO_VE.TEXTO`) }}
          </p>
          <p
            ref="recado"
            data-recado
            class="px-4 py-3 m-0 text-sm rounded-xl bg-n-alpha-1 text-n-slate-12"
          >
            {{ t(`${NS}.SO_VE.RECADO`) }}
          </p>
          <div class="flex flex-wrap items-center gap-3 mt-1">
            <AgenteBotao data-copiar-recado tamanho="lg" @click="copiarRecado">
              {{ t(`${NS}.SO_VE.COPIAR`) }}
            </AgenteBotao>
            <span
              role="status"
              data-recado-copiado
              class="text-sm font-medium"
              :class="copiou === 'sim' ? 'text-n-teal-11' : 'text-n-slate-12'"
            >
              <template v-if="copiou === 'sim'">
                {{ t(`${NS}.SO_VE.COPIADO`) }}
              </template>
              <template v-else-if="copiou === 'nao'">
                {{ t(`${NS}.SO_VE.NAO_COPIOU`) }}
              </template>
            </span>
          </div>
        </div>
      </div>
    </template>
  </TopoDaCotacao>
</template>
