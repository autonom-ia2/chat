<script setup>
// #3776 — no celular e no tablet, as partes do canal num controle só: o botão diz em que parte a pessoa está, o que ela
// tem (do tablet para cima), e "Menu"; o toque abre o mesmo cartão do computador (nome e uma linha de cada parte) logo abaixo, sem cobrir a tela. Escolher
// uma parte, ou apertar Esc, fecha. Se outra parte tem problema, o ponto aparece já no botão fechado.
import { computed, ref, useId, watch } from 'vue';
import MenuDasPartes from './MenuDasPartes.vue';
import { VISAO_GERAL } from './partesDoCanal';

const props = defineProps({
  partes: { type: Array, required: true },
  atual: { type: String, required: true },
  pontos: { type: Object, default: () => ({}) },
  destino: { type: Function, required: true },
  soVer: { type: Boolean, default: false },
});

const aberto = ref(false);
const botao = ref(null);
const idDaLista = `partes-${useId()}`;

const parteAtual = computed(
  () => props.partes.find(({ chave }) => chave === props.atual) || {}
);
// O ponto de outra parte: vermelho (a pessoa resolve) vem antes do âmbar (é nosso).
const pontoDeOutra = computed(() => {
  // O ponto da Visão geral só existe quando o topo já mostra o cartão do problema, logo acima: não se repete aqui.
  const outros = Object.entries(props.pontos)
    .filter(([chave]) => chave !== props.atual && chave !== VISAO_GERAL)
    .map(([, cor]) => cor);
  if (outros.includes('vermelho')) return 'vermelho';
  return outros.includes('ambar') ? 'ambar' : '';
});
const COR_DO_PONTO = {
  vermelho: 'bg-n-ruby-9',
  ambar: 'bg-n-amber-10 ring-2 ring-n-amber-4',
};

const fechar = ({ voltarFoco = false } = {}) => {
  aberto.value = false;
  if (voltarFoco) botao.value?.focus();
};
watch(
  () => props.atual,
  () => fechar()
);
</script>

<template>
  <div data-trocar-de-parte @keydown.esc="fechar({ voltarFoco: true })">
    <button
      ref="botao"
      type="button"
      :aria-expanded="aberto"
      :aria-controls="idDaLista"
      data-abrir-partes
      class="flex items-center w-full gap-3 px-4 py-2.5 transition text-start min-h-12 rounded-2xl bg-n-alpha-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
      @click="aberto = !aberto"
    >
      <span
        class="grid rounded-lg shrink-0 size-9 place-items-center bg-n-blue-3 text-n-blue-11 dark:bg-n-blue-4"
        aria-hidden="true"
      >
        <span class="size-5" :class="parteAtual.icone" />
      </span>
      <span class="flex flex-col flex-1 min-w-0">
        <span class="sr-only">
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.MENU.ROTULO') }}
        </span>
        <span
          class="text-base font-semibold truncate text-n-slate-12"
          data-parte-atual
        >
          {{ $t(`CANAIS_DE_ATENDIMENTO.CANAL.PARTES.${atual}.NOME`) }}
        </span>
        <!-- A linha do que a parte tem: no tablet ela cabe inteira; no celular o nome basta e o cartão da parte vem logo
             abaixo (cortada no meio da palavra, parecia quebrada). -->
        <span class="hidden text-sm truncate text-n-slate-11 sm:block">
          {{
            $t(
              `CANAIS_DE_ATENDIMENTO.CANAL.PARTES.${atual}.${parteAtual.descricao || 'DESCRICAO'}`
            )
          }}
        </span>
      </span>
      <span
        v-if="pontoDeOutra"
        class="rounded-full shrink-0 size-2"
        :class="COR_DO_PONTO[pontoDeOutra]"
        :data-ponto-de-outra="pontoDeOutra"
      >
        <span class="sr-only">
          {{
            $t(
              `CANAIS_DE_ATENDIMENTO.CANAL.MENU.OUTRA_${pontoDeOutra === 'ambar' ? 'AMBAR' : 'VERMELHO'}`
            )
          }}
        </span>
      </span>
      <span
        class="inline-flex items-center gap-1 text-sm font-semibold shrink-0 text-n-blue-11"
      >
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.MENU.TROCAR') }}
        <span
          class="transition-transform i-lucide-chevron-down size-4 motion-reduce:transition-none"
          :class="{ 'rotate-180': aberto }"
          aria-hidden="true"
        />
      </span>
    </button>
    <MenuDasPartes
      v-show="aberto"
      :id="idDaLista"
      class="mt-2"
      :partes="partes"
      :atual="atual"
      :pontos="pontos"
      :destino="destino"
      :so-ver="soVer"
      @trocar="chave => fechar({ voltarFoco: chave === atual })"
    />
  </div>
</template>
