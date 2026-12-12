<script setup>
import { nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import { useQuemAdministraAConta } from './useQuemAdministraAConta';

// #3704 PR 4 (decisão 6, a mesma da Conexão) — para quem só vê: quem resolve (os nomes de quem administra a conta) e o
// recado pronto, com "Copiar o recado". O "copiado" só aparece depois de a cópia dar certo; se ela falhar, o recado
// fica selecionado para a pessoa copiar à mão.
const props = defineProps({
  recado: { type: String, required: true },
  // O pedido antes do recado; vazio, "Mande este recado:".
  pedido: { type: String, default: '' },
});

const { t } = useI18n();
const NS = 'INSURANCE.AGENTE_NOVO.PROBLEMA.RECADO';
const { nomes, quantos } = useQuemAdministraAConta();
const texto = ref(null);
// '' | 'copiado' | 'falhou'
const resultado = ref('');

const selecionar = () => {
  const selecao = window.getSelection?.();
  if (!selecao || !texto.value) return;
  const faixa = document.createRange();
  faixa.selectNodeContents(texto.value);
  selecao.removeAllRanges();
  selecao.addRange(faixa);
};

const copiar = async () => {
  try {
    await copyTextToClipboard(props.recado);
    resultado.value = 'copiado';
  } catch (e) {
    resultado.value = 'falhou';
    await nextTick();
    selecionar();
  }
};
</script>

<template>
  <div data-recado class="flex flex-col gap-3">
    <p class="m-0 text-sm text-n-slate-11">
      {{
        nomes ? t(`${NS}.QUEM`, { nomes }, quantos) : t(`${NS}.QUEM_GERAL`)
      }}
      {{ pedido || t(`${NS}.MANDE`) }}
    </p>
    <p
      ref="texto"
      data-recado-texto
      class="px-4 py-3 m-0 text-sm italic rounded-xl bg-n-alpha-1 text-n-slate-12 border-s-4 border-n-blue-8"
    >
      {{ recado }}
    </p>
    <div class="flex flex-wrap items-center gap-3">
      <AgenteBotao
        data-copiar-recado
        tamanho="lg"
        icone="i-lucide-copy"
        @click="copiar"
      >
        {{ t(`${NS}.COPIAR`) }}
      </AgenteBotao>
      <p
        v-if="resultado === 'copiado'"
        data-recado-copiado
        role="status"
        class="flex items-center gap-1.5 m-0 text-sm font-medium text-n-teal-11"
      >
        <span class="i-lucide-check size-4 shrink-0" aria-hidden="true" />
        {{
          nomes ? t(`${NS}.COPIADO`, { nomes }) : t(`${NS}.COPIADO_GERAL`)
        }}
      </p>
      <p
        v-else-if="resultado === 'falhou'"
        data-recado-nao-copiou
        role="status"
        class="m-0 text-sm text-n-slate-11"
      >
        {{ t(`${NS}.NAO_COPIOU`) }}
      </p>
    </div>
  </div>
</template>
