<script setup>
// #3651 — o aviso das telas de conectar: um quadro com cor, símbolo, título, texto e os botões que resolvem. A cor nunca
// vem sozinha: o símbolo e o título dizem o que é. `alerta` é para o que interrompe a pessoa; o resto é só situação.
// No celular o símbolo fica em cima, para o texto e os botões usarem a largura toda. O slot `rodape` vem depois dos botões.
import { computed } from 'vue';

const props = defineProps({
  // 'ambar' (precisa de você), 'rubi' (bloqueio), 'azul' (espera, nada a fazer) ou 'verde' (deu certo).
  tom: { type: String, default: 'ambar' },
  titulo: { type: String, required: true },
  texto: { type: String, default: '' },
  icone: { type: String, default: '' },
  alerta: { type: Boolean, default: false },
  // O símbolo gira: a tela está tentando sozinha.
  girando: { type: Boolean, default: false },
});

const TONS = {
  ambar: {
    quadro: 'bg-n-amber-2 ring-n-amber-6',
    selo: 'bg-n-amber-4 text-n-amber-11',
    icone: 'i-lucide-triangle-alert',
  },
  rubi: {
    quadro: 'bg-n-ruby-2 ring-n-ruby-6',
    selo: 'bg-n-ruby-4 text-n-ruby-11',
    icone: 'i-lucide-shield-alert',
  },
  azul: {
    quadro: 'bg-n-blue-2 ring-n-blue-6',
    selo: 'bg-n-blue-4 text-n-blue-11',
    icone: 'i-lucide-clock-3',
  },
  verde: {
    quadro: 'bg-n-teal-2 ring-n-teal-6',
    selo: 'bg-n-teal-4 text-n-teal-11',
    icone: 'i-lucide-circle-check',
  },
};
const visual = computed(() => TONS[props.tom] || TONS.ambar);
</script>

<template>
  <div
    data-aviso
    :data-tom="tom"
    class="flex flex-col gap-3 p-4 rounded-2xl ring-1 ring-inset sm:flex-row sm:items-start sm:gap-4 sm:p-5"
    :class="visual.quadro"
  >
    <span
      class="grid shrink-0 place-items-center rounded-xl size-9 sm:size-10"
      :class="visual.selo"
      aria-hidden="true"
    >
      <span
        class="size-5"
        :class="[
          girando
            ? 'i-lucide-loader-circle animate-spin motion-reduce:animate-none'
            : icone || visual.icone,
        ]"
      />
    </span>
    <div class="flex flex-col flex-1 min-w-0 gap-3">
      <!-- tabindex -1: a tela pode levar o foco ao que aconteceu (o leitor lê o título), sem destacar um botão. -->
      <div
        data-aviso-titulo
        tabindex="-1"
        class="flex flex-col gap-1 outline-none"
        :role="alerta ? 'alert' : 'status'"
      >
        <p class="m-0 text-base font-semibold text-n-slate-12 text-balance">
          {{ titulo }}
        </p>
        <p v-if="texto" class="m-0 text-base leading-relaxed text-n-slate-12">
          {{ texto }}
        </p>
        <!-- O que completa o texto e precisa ser anunciado junto (o lugar e o que fazer, #3774): o mt-2 com o gap-1 dá o
             mesmo respiro do gap-3 de fora. -->
        <div v-if="$slots.anunciado" class="flex flex-col gap-3 mt-2">
          <slot name="anunciado" />
        </div>
      </div>
      <slot />
      <div
        v-if="$slots.acoes"
        class="flex flex-col gap-2 sm:flex-row sm:flex-wrap sm:items-center"
      >
        <slot name="acoes" />
      </div>
      <slot name="rodape" />
    </div>
  </div>
</template>
