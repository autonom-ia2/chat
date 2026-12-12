<script setup>
// #3669 — o menu das partes do canal: um cartão à esquerda no computador (nome e uma linha do que a parte tem) e uma fila
// de pílulas no celular, que rola para o lado. A parte com problema leva um ponto (vermelho: a pessoa resolve; âmbar: é
// nosso), e o ponto tem texto para leitor de tela. Cada item é um link de verdade: abre em outra aba e volta com o
// "voltar" do navegador.
import { nextTick, onMounted, ref, watch } from 'vue';

const props = defineProps({
  // [{ chave, icone }]
  partes: { type: Array, required: true },
  atual: { type: String, required: true },
  // { [chave]: 'vermelho' | 'ambar' }
  pontos: { type: Object, default: () => ({}) },
  // (chave) => destino do router-link
  destino: { type: Function, required: true },
});

const emit = defineEmits(['trocar']);

const COR_DO_PONTO = { vermelho: 'bg-n-ruby-9', ambar: 'bg-n-amber-9' };

// No celular a fila de pílulas rola para o lado: a parte aberta vem para o meio, para a pessoa ver onde está. Só a fila
// rola; a página fica onde está.
const fila = ref(null);
const centralizarAtual = async () => {
  await nextTick();
  const lista = fila.value;
  const item = lista?.querySelector('[aria-current="page"]')?.parentElement;
  if (!item || lista.scrollWidth <= lista.clientWidth) return;
  lista.scrollLeft =
    item.offsetLeft -
    lista.offsetLeft -
    (lista.clientWidth - item.offsetWidth) / 2;
};
onMounted(centralizarAtual);
watch(() => props.atual, centralizarAtual);
</script>

<template>
  <nav
    :aria-label="$t('CANAIS_DE_ATENDIMENTO.CANAL.MENU.ROTULO')"
    class="lg:p-2 lg:shadow-sm lg:rounded-2xl lg:bg-n-solid-1 lg:ring-1 lg:ring-inset lg:ring-n-weak dark:lg:ring-n-slate-6"
    data-menu-das-partes
  >
    <ul
      ref="fila"
      class="flex gap-2 p-0 m-0 -mx-1 overflow-x-auto list-none lg:flex-col lg:gap-1 lg:mx-0 lg:overflow-visible [scrollbar-width:none]"
    >
      <li
        v-for="parte in partes"
        :key="parte.chave"
        class="shrink-0 px-1 lg:px-0"
      >
        <router-link
          :to="destino(parte.chave)"
          :aria-current="parte.chave === atual ? 'page' : undefined"
          :data-parte="parte.chave"
          class="flex items-center gap-3 px-4 transition min-h-11 rounded-full ring-1 ring-inset lg:items-start lg:px-3 lg:py-2.5 lg:rounded-xl lg:ring-0 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          :class="
            parte.chave === atual
              ? 'bg-n-heroi text-white ring-n-heroi dark:bg-n-blue-9 dark:ring-n-blue-9 lg:bg-n-blue-3 lg:text-n-blue-11 dark:lg:bg-n-blue-4'
              : 'bg-n-solid-1 text-n-slate-12 ring-n-weak dark:ring-n-slate-6 hover:bg-n-alpha-2 lg:bg-transparent'
          "
          @click="emit('trocar', parte.chave)"
        >
          <span
            class="hidden size-5 shrink-0 lg:block lg:mt-0.5"
            :class="parte.icone"
            aria-hidden="true"
          />
          <span class="flex flex-col min-w-0 lg:flex-1">
            <span
              class="text-sm font-semibold whitespace-nowrap lg:text-base lg:whitespace-normal"
            >
              {{ $t(`CANAIS_DE_ATENDIMENTO.CANAL.PARTES.${parte.chave}.NOME`) }}
            </span>
            <span
              class="hidden text-xs lg:block"
              :class="
                parte.chave === atual ? 'text-n-blue-11' : 'text-n-slate-11'
              "
            >
              {{
                $t(
                  `CANAIS_DE_ATENDIMENTO.CANAL.PARTES.${parte.chave}.${parte.descricao || 'DESCRICAO'}`
                )
              }}
            </span>
          </span>
          <span
            v-if="pontos[parte.chave]"
            class="rounded-full shrink-0 size-2 lg:mt-2"
            :class="COR_DO_PONTO[pontos[parte.chave]]"
            :data-ponto="pontos[parte.chave]"
          >
            <span class="sr-only">
              {{
                $t(
                  `CANAIS_DE_ATENDIMENTO.CANAL.MENU.PONTO_${pontos[parte.chave] === 'ambar' ? 'AMBAR' : 'VERMELHO'}`
                )
              }}
            </span>
          </span>
        </router-link>
      </li>
    </ul>
  </nav>
</template>
