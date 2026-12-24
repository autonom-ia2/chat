<script setup>
import { computed, onBeforeUnmount, onMounted, onUnmounted, ref } from 'vue';
import { useEventListener } from '@vueuse/core';
import TeleportWithDirection from 'dashboard/components-next/TeleportWithDirection.vue';

// A janela de Cuidar dos comentários (#4059): folha de baixo no celular, janela no computador. Só o meio rola; o botão fica preso no pé,
// à vista também com o teclado do celular aberto. O `<dialog>` prende o foco, fecha com Esc e devolve o foco a quem abriu.
defineProps({ titulo: { type: String, required: true } });
const emit = defineEmits(['fechar']);
defineOptions({ inheritAttrs: false });
const janela = ref(null);
const altura = ref(null);
// O teclado do celular come a parte de baixo da tela. A barra do navegador, menor que isto, não conta.
const TECLADO_MIN = 120;
const teclado = computed(
  () => altura.value !== null && window.innerHeight - altura.value > TECLADO_MIN
);
const topo = ref(0);
const medir = () => {
  const visivel = window.visualViewport;
  // Com a página ampliada pelos dedos, a medida é da lente, não da tela.
  if (!visivel || visivel.scale > 1) return;
  altura.value = visivel.height;
  topo.value = visivel.offsetTop;
};
useEventListener(() => window.visualViewport, ['resize', 'scroll'], medir);
const estilo = computed(() =>
  teclado.value
    ? { height: `${altura.value}px`, top: `${topo.value}px`, bottom: 'auto' }
    : undefined
);

let focoAnterior = null;
onMounted(() => {
  focoAnterior = document.activeElement;
  janela.value.showModal();
  medir();
});
onBeforeUnmount(() => janela.value?.close());
onUnmounted(() => {
  if (focoAnterior?.isConnected) focoAnterior.focus();
});
</script>

<template>
  <TeleportWithDirection>
    <dialog
      ref="janela"
      v-bind="$attrs"
      aria-labelledby="titulo-da-janela-do-cuidado"
      data-ia-janela
      class="fixed inset-0 m-0 h-dvh max-h-none w-screen max-w-none flex-col justify-end overflow-hidden border-0 bg-transparent p-0 pe-[var(--guia-ao-lado,0px)] text-n-slate-12 outline-none backdrop:bg-black/60 open:flex sm:items-center sm:justify-center"
      :class="!teclado && 'pb-[var(--guia-embaixo,0px)]'"
      :style="estilo"
      @cancel.prevent="emit('fechar')"
      @close="emit('fechar')"
      @click.self="emit('fechar')"
    >
      <section
        class="flex max-h-full min-h-0 w-full flex-col gap-4 rounded-t-3xl bg-n-solid-1 p-4 shadow-xl sm:max-w-lg sm:rounded-3xl sm:p-6"
        :class="!teclado && 'pb-8'"
      >
        <div class="flex shrink-0 items-center justify-between gap-3">
          <h2
            id="titulo-da-janela-do-cuidado"
            class="m-0 text-xl font-semibold text-n-slate-12"
          >
            {{ titulo }}
          </h2>
          <button
            type="button"
            data-ia-janela-fechar
            :aria-label="$t('META_ADS_COMMENTS_AI.FILA.FECHAR')"
            class="grid size-11 shrink-0 place-items-center rounded-full border-0 bg-n-alpha-2 text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            @click="emit('fechar')"
          >
            <span class="i-lucide-x size-5" aria-hidden="true" />
          </button>
        </div>
        <div class="-m-1 flex min-h-0 flex-col gap-4 overflow-y-auto p-1">
          <slot :teclado="teclado" />
        </div>
        <div class="mt-2 flex shrink-0 flex-col gap-3">
          <slot name="pe" :teclado="teclado" />
        </div>
      </section>
    </dialog>
  </TeleportWithDirection>
</template>
