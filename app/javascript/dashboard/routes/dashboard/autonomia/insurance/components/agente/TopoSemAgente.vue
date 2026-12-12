<script setup>
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useCanManage } from 'dashboard/composables/useCanManage';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import TopoDaCotacao from '../casca/TopoDaCotacao.vue';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import { useCriarOAgente } from './useCriarOAgente';

// #3704 PR 2 — o topo da aba quando a conta ainda não tem o Agente de Cotação: a frase, o selo "Ainda não criado" e
// um passo só, "Criar o agente", que abre a gaveta. Criar segue a permissão da Cotação (decisão 6); quem só vê ganha
// o recado pronto para mandar a quem administra a conta.
const { t } = useI18n();
const NS = 'INSURANCE.AGENTE_CRIAR';
const canManage = useCanManage('insurance_manage');
const { criando } = useCriarOAgente();

const abrirCriar = () => {
  criando.value = true;
};

// "Copiado" só depois de a cópia dar certo; se falhar, o recado fica selecionado para copiar à mão.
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
</script>

<template>
  <TopoDaCotacao
    data-topo-do-agente
    :contexto="t('INSURANCE.CASCA.CONTEXTO')"
    :frase="canManage ? t(`${NS}.TOPO.FRASE`) : t(`${NS}.TOPO.FRASE_SO_VE`)"
    :linha="[t(`${NS}.TOPO.APOIO`)]"
    :selo="{ texto: t(`${NS}.TOPO.SELO`), tom: 'neutro' }"
  >
    <template v-if="$slots.plano" #plano>
      <slot name="plano" />
    </template>
    <template #destaque>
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
            {{ t(`${NS}.DESTAQUE.TITULO`) }}
          </p>
          <p class="m-0 text-sm text-n-slate-11">
            {{ t(`${NS}.DESTAQUE.TEXTO`) }}
          </p>
          <div class="mt-1">
            <AgenteBotao data-criar-agente tamanho="lg" @click="abrirCriar">
              {{ t(`${NS}.DESTAQUE.CRIAR`) }}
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
