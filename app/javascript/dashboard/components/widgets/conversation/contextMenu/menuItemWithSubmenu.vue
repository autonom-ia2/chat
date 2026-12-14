<script setup>
import { computed, inject, nextTick, ref, useTemplateRef } from 'vue';
import { useWindowSize, useElementBounding } from '@vueuse/core';

import { CHAVE_DO_SUBMENU } from 'dashboard/components-next/Conversation/ListaDeConversas/fixar/useMenuComTeclado';

const props = defineProps({
  option: {
    type: Object,
    default: () => {},
  },
  subMenuAvailable: {
    type: Boolean,
    default: true,
  },
});

// #3363: com mouse, as opções abrem ao passar por cima. Pelo teclado (useMenuComTeclado) e no toque, uma por vez; no
// toque elas abrem embaixo do próprio item.
const submenuAberto = inject(CHAVE_DO_SUBMENU, ref(null));
const aberto = computed(() => submenuAberto.value === props.option.key);
const aoPassarOMouse = ({ pointerType }) => {
  if (pointerType === 'mouse') submenuAberto.value = null;
};

const menuRef = useTemplateRef('menuRef');
const aoTocar = async () => {
  if (!props.subMenuAvailable || !window.matchMedia?.('(hover: none)').matches)
    return;
  submenuAberto.value = aberto.value ? null : props.option.key;
  if (!aberto.value) return;
  // Perto da borda de baixo, as opções abririam fora da vista.
  await nextTick();
  menuRef.value?.scrollIntoView({ block: 'nearest' });
};
const { width: windowWidth, height: windowHeight } = useWindowSize();
const { bottom, right } = useElementBounding(menuRef);

// Vertical position
const verticalPosition = computed(() => {
  const SUBMENU_HEIGHT = 240; // 15rem in pixels
  const spaceBelow = windowHeight.value - bottom.value;
  return spaceBelow < SUBMENU_HEIGHT ? 'bottom-0' : 'top-0';
});

// Horizontal position
const horizontalPosition = computed(() => {
  const SUBMENU_WIDTH = 240;
  const spaceRight = windowWidth.value - right.value;
  return spaceRight < SUBMENU_WIDTH ? 'right-full' : 'left-full';
});

const submenuPosition = computed(() => [
  verticalPosition.value,
  horizontalPosition.value,
]);
</script>

<template>
  <div
    ref="menuRef"
    class="text-n-slate-12 menu-with-submenu min-width-calc w-full p-1 flex items-center h-7 rounded-md relative bg-n-alpha-3/50 backdrop-blur-[100px] justify-between hover:bg-n-brand/10 cursor-pointer dark:hover:bg-n-solid-3 outline-none focus-visible:!bg-n-brand focus-visible:text-white [@media(hover:none)]:!min-h-11 [@media(hover:none)]:!h-auto [@media(hover:none)]:!w-64 [@media(hover:none)]:!px-2 [@media(hover:none)]:!py-0 [@media(hover:none)]:flex-wrap [@media(hover:none)]:!bg-transparent [@media(hover:none)]:!backdrop-blur-none"
    :class="!subMenuAvailable ? 'opacity-50 cursor-not-allowed' : ''"
    role="menuitem"
    tabindex="-1"
    aria-haspopup="menu"
    :aria-expanded="aberto"
    :aria-disabled="!subMenuAvailable"
    :data-submenu="option.key"
    @click="aoTocar"
    @pointerenter="aoPassarOMouse"
  >
    <div class="flex items-center h-4 [@media(hover:none)]:h-11">
      <fluent-icon :icon="option.icon" size="14" class="menu-icon" />
      <p class="my-0 mx-2 text-xs [@media(hover:none)]:text-sm">
        {{ option.label }}
      </p>
    </div>
    <fluent-icon
      icon="chevron-right"
      size="12"
      :class="aberto && '[@media(hover:none)]:rotate-90'"
    />
    <div
      v-if="subMenuAvailable"
      class="submenu bg-n-alpha-3 backdrop-blur-[100px] p-1 shadow-lg rounded-md absolute hidden max-h-[15rem] overflow-y-auto overflow-x-hidden cursor-pointer text-n-slate-12 [@media(hover:none)]:!static [@media(hover:none)]:!w-full [@media(hover:none)]:!max-h-none [@media(hover:none)]:!shadow-none [@media(hover:none)]:!bg-transparent [@media(hover:none)]:!backdrop-blur-none [@media(hover:none)]:!ps-4 [@media(hover:none)]:!pt-2"
      :class="[
        ...submenuPosition,
        aberto ? '!block' : '[@media(hover:none)]:!hidden',
      ]"
      role="menu"
      :aria-label="option.label"
      @click.stop
    >
      <slot />
    </div>
  </div>
</template>

<style scoped lang="scss">
.menu-with-submenu {
  min-width: calc(6.25rem * 2);

  &:hover {
    .submenu {
      @apply block;
    }
  }
}
</style>
