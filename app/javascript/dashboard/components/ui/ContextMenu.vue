<script setup>
import {
  computed,
  ref,
  onMounted,
  nextTick,
  onUnmounted,
  useTemplateRef,
  inject,
} from 'vue';
import { useWindowSize, useElementBounding, useScrollLock } from '@vueuse/core';

import TeleportWithDirection from 'dashboard/components-next/TeleportWithDirection.vue';

const props = defineProps({
  x: { type: Number, default: 0 },
  y: { type: Number, default: 0 },
  closeOnFocusOut: { type: Boolean, default: true },
  // #3363: em tela sem mouse, o lugar do menu fica o de quando ele abriu (as opções que crescem rolam por dentro) e um
  // fundo invisível fecha ao tocar fora, sem abrir o que está embaixo.
  telaDeToque: { type: Boolean, default: false },
});

const emit = defineEmits(['close']);

const elementToLock = inject('contextMenuElementTarget', null);

const menuRef = useTemplateRef('menuRef');

const scrollLockElement = computed(() => {
  if (!elementToLock?.value) return null;
  return elementToLock.value?.$el;
});

const isLocked = useScrollLock(scrollLockElement);

const { width: windowWidth, height: windowHeight } = useWindowSize();
const { width: menuWidth, height: menuHeight } = useElementBounding(menuRef);

const PADDING = 16;
const semMouse =
  props.telaDeToque && Boolean(window.matchMedia?.('(hover: none)').matches);
const tamanhoAoAbrir = ref(null);

const calculatePosition = (x, y, menuW, menuH, windowW, windowH) => {
  // Initial position
  let left = x;
  let top = y;
  // Boundary checks
  const isOverflowingRight = left + menuW > windowW - PADDING;
  const isOverflowingBottom = top + menuH > windowH - PADDING;
  // Adjust position if overflowing
  if (isOverflowingRight) left = windowW - menuW - PADDING;
  if (isOverflowingBottom) top = windowH - menuH - PADDING;
  return {
    left: Math.max(PADDING, left),
    top: Math.max(PADDING, top),
  };
};

const position = computed(() => {
  if (!menuRef.value) return { top: `${props.y}px`, left: `${props.x}px` };

  const { left, top } = calculatePosition(
    props.x,
    props.y,
    tamanhoAoAbrir.value?.largura ?? menuWidth.value,
    tamanhoAoAbrir.value?.altura ?? menuHeight.value,
    windowWidth.value,
    windowHeight.value
  );

  return {
    top: `${top}px`,
    left: `${left}px`,
    ...(semMouse && {
      '--altura-do-menu': `${windowHeight.value - top - PADDING}px`,
    }),
  };
});

onMounted(() => {
  isLocked.value = true;
  nextTick(() => {
    if (semMouse && menuRef.value) {
      const { offsetWidth: largura, offsetHeight: altura } = menuRef.value;
      tamanhoAoAbrir.value = { largura, altura };
    }
    menuRef.value?.focus();
  });
});

const handleClose = () => {
  isLocked.value = false;
  emit('close');
};

const handleFocusOut = event => {
  // Keep the menu open while focus stays inside it (e.g. the label search
  // input); close it once focus leaves the menu entirely.
  if (!props.closeOnFocusOut || menuRef.value?.contains(event.relatedTarget)) {
    return;
  }
  handleClose();
};

onUnmounted(() => {
  isLocked.value = false;
});
</script>

<template>
  <TeleportWithDirection to="body">
    <!-- mousedown.prevent: sem ele o menu perde o foco e some antes do clique, que cairia no card embaixo. -->
    <div
      v-if="semMouse"
      class="fixed inset-0 z-[9998] touch-none"
      data-fundo-do-menu
      @mousedown.prevent
      @click="handleClose"
    />
    <div
      ref="menuRef"
      class="fixed outline-none z-[9999] cursor-pointer"
      :style="position"
      tabindex="0"
      @focusout="handleFocusOut"
    >
      <slot />
    </div>
  </TeleportWithDirection>
</template>
