<script setup>
import { nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useCanManage } from 'dashboard/composables/useCanManage';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import TopoDaCotacao from '../casca/TopoDaCotacao.vue';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import { useCriarOAgente } from './useCriarOAgente';
import { useQuemAdministraAConta } from './useQuemAdministraAConta';
import { useConectarPrimeiro } from './useConectarPrimeiro';

// #3704 PR 2 — o topo da aba quando a conta ainda não tem o Agente de Cotação: a frase e um passo só, "Criar o agente",
// que abre a gaveta. Criar segue a permissão da Cotação (decisão 6); quem só vê ganha o nome de quem administra a conta
// e o recado pronto para mandar a essa pessoa.
// #3719 PR 3c: com os dias grátis guardados e o Aggilizador sem conectar, o passo é conectar (useConectarPrimeiro).
const { t } = useI18n();
const NS = 'INSURANCE.AGENTE_CRIAR';
const canManage = useCanManage('insurance_manage');
const { criando } = useCriarOAgente();
const { nomes, quantos } = useQuemAdministraAConta();
const { conectarPrimeiro, podeConectar, verAConexao, irParaAConexao } =
  useConectarPrimeiro();

const abrirCriar = () => {
  criando.value = true;
};

// "Copiado" só depois de a cópia dar certo. Se falhar, o recado vira um campo só de leitura, já selecionado: no
// computador, Ctrl+C ou Command+C; no celular, tocar e segurar abre o "Copiar" (uma seleção feita pelo código num
// parágrafo não abre). Selecionar não pode rolar o cartão do topo (o fundo dele esconde o que passa da borda).
const campoDoRecado = ref(null);
const copiou = ref(null);
const selecionarRecado = () => {
  campoDoRecado.value?.focus({ preventScroll: true });
  campoDoRecado.value?.select();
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
        <div
          v-if="canManage"
          class="flex flex-col flex-1 gap-4 min-w-0 sm:flex-row sm:items-center sm:justify-between"
        >
          <div class="flex flex-col gap-0.5 min-w-0">
            <span class="text-xs font-semibold text-n-blue-11">
              {{ t(`${NS}.DESTAQUE.ROTULO`) }}
            </span>
            <p class="m-0 text-base font-semibold">
              {{
                conectarPrimeiro
                  ? t(`${NS}.DESTAQUE.CONECTAR_TITULO`)
                  : t(`${NS}.DESTAQUE.TITULO`)
              }}
            </p>
            <p class="m-0 text-sm text-n-slate-11">
              {{
                conectarPrimeiro
                  ? t(`${NS}.DESTAQUE.CONECTAR_TEXTO`)
                  : t(`${NS}.DESTAQUE.TEXTO`)
              }}
            </p>
          </div>
          <div
            v-if="conectarPrimeiro"
            data-conectar-primeiro
            class="flex flex-col w-full gap-2 shrink-0 sm:w-auto"
          >
            <AgenteBotao tamanho="lg" @click="irParaAConexao">
              {{ podeConectar ? t(`${NS}.DESTAQUE.CONECTAR`) : verAConexao }}
            </AgenteBotao>
            <AgenteBotao
              data-criar-agente
              variante="fantasma"
              @click="abrirCriar"
            >
              {{ t(`${NS}.DESTAQUE.CRIAR_AGORA`) }}
            </AgenteBotao>
          </div>
          <AgenteBotao
            v-else
            data-criar-agente
            tamanho="lg"
            class="w-full shrink-0 sm:w-auto"
            @click="abrirCriar"
          >
            {{ t(`${NS}.DESTAQUE.CRIAR`) }}
          </AgenteBotao>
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
          <textarea
            v-if="copiou === 'nao'"
            ref="campoDoRecado"
            data-recado
            data-recado-campo
            readonly
            rows="3"
            :aria-label="t(`${NS}.SO_VE.TITULO`)"
            class="w-full px-4 py-3 m-0 text-sm italic border-0 outline-none resize-none min-h-28 rounded-xl bg-n-alpha-1 text-n-slate-12 border-s-4 border-n-blue-8 focus-visible:ring-2 focus-visible:ring-n-blue-9"
            :value="t(`${NS}.SO_VE.RECADO`)"
          />
          <p
            v-else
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
