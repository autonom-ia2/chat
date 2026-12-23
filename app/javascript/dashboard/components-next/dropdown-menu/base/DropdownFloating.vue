<script setup>
import { ref } from 'vue';
import { useResizeObserver } from '@vueuse/core';
import { useDropdownPosition } from 'dashboard/composables/useDropdownPosition';
import TeleportWithDirection from 'dashboard/components-next/TeleportWithDirection.vue';

const { trigger } = defineProps({
  trigger: {
    type: Function,
    required: true,
  },
});

const menuRef = ref(null);

// O lado em que a lista abre depende da altura que ela teria com lugar de sobra: a
// lista já encolhida caberia sempre embaixo, com três opções. 17.6875rem é o máximo.
const MAIOR_LISTA_REM = 17.6875;
const alturaInteira = ref(0);
useResizeObserver(menuRef, () => {
  const menu = menuRef.value;
  if (!menu) return;
  const opcoes = menu.querySelector('.n-dropdown-section > ul');
  const rem = parseFloat(getComputedStyle(document.documentElement).fontSize);
  const escondido = opcoes
    ? Math.min(opcoes.scrollHeight, MAIOR_LISTA_REM * rem) - opcoes.clientHeight
    : 0;
  alturaInteira.value = menu.offsetHeight + Math.max(0, escondido);
});

const { fixedPosition } = useDropdownPosition(trigger, menuRef, true, {
  align: 'start',
  fullHeight: alturaInteira,
});
</script>

<template>
  <TeleportWithDirection to="body">
    <div
      data-dropdown-menu
      class="overflow-y-auto"
      :class="fixedPosition.class"
      :style="[
        fixedPosition.style,
        { '--altura-da-lista': fixedPosition.style.maxHeight },
      ]"
    >
      <!-- #4084: a moldura fica inteira e só as opções rolam. A altura para no meio
        de uma opção (2.75rem cada), sinal de que tem mais. A busca e as bordas
        ocupam 4rem; a segunda conta é da lista que começa com um título. -->
      <div
        ref="menuRef"
        class="[&>*]:!static [&_.n-dropdown-section>ul]:max-h-[clamp(3.9375rem,calc(1.1875rem_+_round(down,var(--altura-da-lista)_-_5.1875rem,2.75rem)),17.6875rem)] [&_.n-dropdown-section>ul:has(>li:first-child:not(.n-dropdown-item))]:max-h-[clamp(6.1875rem,calc(3.4375rem_+_round(down,var(--altura-da-lista)_-_7.4375rem,2.75rem)),17.1875rem)]"
      >
        <slot />
      </div>
    </div>
  </TeleportWithDirection>
</template>
