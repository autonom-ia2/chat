<script setup>
// #3669 — o menu das partes do canal: um cartão com o nome e uma linha do que a parte tem. A parte com problema leva um
// ponto (vermelho: a pessoa resolve; âmbar: aviso para ver). Cada item é um link de verdade: abre em outra aba e volta
// com o "voltar" do navegador.
// #3776: no computador ele fica preso na coluna da esquerda; no celular e no tablet ele abre pelo TrocarDeParte, o
// mesmo cartão, em vez de uma fila de pílulas que ocupava a primeira tela. A parte com ponto troca a linha do que tem
// pelo motivo, na cor do ponto: a bolinha nunca fica sem explicação.
defineProps({
  // [{ chave, icone, descricao }]
  partes: { type: Array, required: true },
  atual: { type: String, required: true },
  // { [chave]: 'vermelho' | 'ambar' }
  pontos: { type: Object, default: () => ({}) },
  // (chave) => destino do router-link
  destino: { type: Function, required: true },
  // Quem só vê e não resolve o problema (o cartão do topo já diz a quem pedir): o motivo vermelho diz o estado, sem
  // cobrar dela uma ação que ela não tem.
  soVer: { type: Boolean, default: false },
});

const emit = defineEmits(['trocar']);

const COR_DO_PONTO = {
  vermelho: 'bg-n-ruby-9',
  ambar: 'bg-n-amber-10 ring-2 ring-n-amber-4',
};
const COR_DO_MOTIVO = { vermelho: 'text-n-ruby-11', ambar: 'text-n-amber-11' };
const MOTIVO = { vermelho: 'MOTIVO_VERMELHO', ambar: 'MOTIVO_AMBAR' };
const motivo = (cor, soVer) =>
  cor === 'vermelho' && soVer ? 'MOTIVO_VERMELHO_SO_VER' : MOTIVO[cor];
</script>

<template>
  <nav
    :aria-label="$t('CANAIS_DE_ATENDIMENTO.CANAL.MENU.ROTULO')"
    class="p-2 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
    data-menu-das-partes
  >
    <ul class="flex flex-col gap-1 p-0 m-0 list-none">
      <li v-for="parte in partes" :key="parte.chave">
        <router-link
          :to="destino(parte.chave)"
          :aria-current="parte.chave === atual ? 'page' : undefined"
          :data-parte="parte.chave"
          class="flex items-start gap-3 px-3 py-2.5 transition min-h-11 rounded-xl focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          :class="
            parte.chave === atual
              ? 'bg-n-blue-3 text-n-blue-11 dark:bg-n-blue-4'
              : 'text-n-slate-12 hover:bg-n-alpha-2'
          "
          @click="emit('trocar', parte.chave)"
        >
          <span
            class="size-5 shrink-0 mt-0.5"
            :class="parte.icone"
            aria-hidden="true"
          />
          <span class="flex flex-col flex-1 min-w-0">
            <span class="text-base font-semibold">
              {{ $t(`CANAIS_DE_ATENDIMENTO.CANAL.PARTES.${parte.chave}.NOME`) }}
            </span>
            <span
              v-if="pontos[parte.chave]"
              class="text-sm font-medium"
              :class="COR_DO_MOTIVO[pontos[parte.chave]]"
              :data-motivo="pontos[parte.chave]"
            >
              {{
                $t(
                  `CANAIS_DE_ATENDIMENTO.CANAL.MENU.${motivo(pontos[parte.chave], soVer)}`
                )
              }}
            </span>
            <span
              v-else
              class="text-sm text-balance"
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
            class="mt-2 rounded-full shrink-0 size-2"
            :class="COR_DO_PONTO[pontos[parte.chave]]"
            :data-ponto="pontos[parte.chave]"
            aria-hidden="true"
          />
        </router-link>
      </li>
    </ul>
  </nav>
</template>
