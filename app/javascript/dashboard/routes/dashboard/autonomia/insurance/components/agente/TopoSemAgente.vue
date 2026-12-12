<script setup>
import { nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useCanManage } from 'dashboard/composables/useCanManage';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import TopoDaCotacao from '../casca/TopoDaCotacao.vue';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import { useCriarOAgente } from './useCriarOAgente';
import { useQuemAdministraAConta } from './useQuemAdministraAConta';

// #3704 PR 2 — o topo da aba quando a conta ainda não tem o Agente de Cotação: a frase e um passo só, "Criar o agente",
// que abre a gaveta. Criar segue a permissão da Cotação (decisão 6); quem só vê ganha o nome de quem administra a conta
// e o recado pronto para mandar a essa pessoa.
const { t } = useI18n();
const NS = 'INSURANCE.AGENTE_CRIAR';
const canManage = useCanManage('insurance_manage');
const { criando } = useCriarOAgente();
const { nomes, quantos } = useQuemAdministraAConta();

const abrirCriar = () => {
  criando.value = true;
};

// "Copiado" só depois de a cópia dar certo; se falhar, o recado fica selecionado para copiar à mão. Selecionar não pode
// rolar o cartão do topo (o fundo dele esconde o que passa da borda): a posição de cada caixa acima volta como estava.
const recado = ref(null);
const copiou = ref(null);
const selecionarRecado = () => {
  const selecao = window.getSelection?.();
  if (!selecao || !recado.value) return;
  const caixas = [];
  for (let el = recado.value.parentElement; el; el = el.parentElement) {
    caixas.push([el, el.scrollTop, el.scrollLeft]);
  }
  const trecho = document.createRange();
  trecho.selectNodeContents(recado.value);
  selecao.removeAllRanges();
  selecao.addRange(trecho);
  caixas.forEach(([el, topo, lado]) => {
    el.scrollTop = topo;
    el.scrollLeft = lado;
  });
};
const copiarRecado = async () => {
  try {
    await copyTextToClipboard(t(`${NS}.SO_VE.RECADO`));
    copiou.value = 'sim';
  } catch (e) {
    copiou.value = 'nao';
    await nextTick();
    selecionarRecado();
  }
};
</script>

<template>
  <TopoDaCotacao
    data-topo-do-agente
    :contexto="t('INSURANCE.CASCA.CONTEXTO')"
    :frase="canManage ? t(`${NS}.TOPO.FRASE`) : t(`${NS}.TOPO.FRASE_SO_VE`)"
    :linha="[t(`${NS}.TOPO.APOIO`)]"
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
          class="items-center justify-center hidden rounded-xl shrink-0 size-10 bg-n-blue-3 text-n-blue-11 sm:flex"
        >
          <span class="i-lucide-bot size-5" />
        </span>
        <div v-if="canManage" class="flex flex-col flex-1 gap-2 min-w-0">
          <p class="m-0 text-base font-semibold">
            {{ t(`${NS}.DESTAQUE.TITULO`) }}
          </p>
          <p class="m-0 text-sm text-n-slate-11">
            {{ t(`${NS}.DESTAQUE.TEXTO`) }}
          </p>
          <div class="w-full mt-1 sm:w-auto">
            <AgenteBotao
              data-criar-agente
              tamanho="lg"
              class="w-full sm:w-auto"
              @click="abrirCriar"
            >
              {{ t(`${NS}.DESTAQUE.CRIAR`) }}
            </AgenteBotao>
          </div>
        </div>
        <div v-else data-so-ve class="flex flex-col flex-1 gap-2 min-w-0">
          <p class="m-0 text-base font-semibold">
            {{ t(`${NS}.SO_VE.TITULO`) }}
          </p>
          <p data-quem-administra class="m-0 text-sm text-n-slate-11">
            {{
              nomes
                ? t(`${NS}.SO_VE.TEXTO`, { nomes }, quantos)
                : t(`${NS}.SO_VE.TEXTO_GERAL`)
            }}
          </p>
          <p
            ref="recado"
            data-recado
            class="px-4 py-3 m-0 text-sm italic rounded-xl bg-n-alpha-1 text-n-slate-12 border-s-4 border-n-blue-8"
          >
            {{ t(`${NS}.SO_VE.RECADO`) }}
          </p>
          <div class="flex flex-wrap items-center gap-3 mt-1">
            <AgenteBotao
              data-copiar-recado
              tamanho="lg"
              class="w-full sm:w-auto"
              @click="copiarRecado"
            >
              {{ t(`${NS}.SO_VE.COPIAR`) }}
            </AgenteBotao>
            <span
              role="status"
              data-recado-copiado
              class="text-sm font-medium"
              :class="copiou === 'sim' ? 'text-n-teal-11' : 'text-n-slate-12'"
            >
              <template v-if="copiou === 'sim'">
                {{
                  nomes
                    ? t(`${NS}.SO_VE.COPIADO`, { nomes })
                    : t(`${NS}.SO_VE.COPIADO_GERAL`)
                }}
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
