<script setup>
import { ref, computed, inject, useId } from 'vue';
import { OnClickOutside } from '@vueuse/components';
import { useI18n } from 'vue-i18n';

import {
  espacoDoGuia,
  guiaOcupaEspaco,
} from 'dashboard/composables/useEspacoDoGuia';
import { JANELA_DO_GUIA } from 'dashboard/composables/useJanelaAberta';
import Button from 'dashboard/components-next/button/Button.vue';
import TeleportWithDirection from 'dashboard/components-next/TeleportWithDirection.vue';

const props = defineProps({
  type: {
    type: String,
    default: 'edit',
    validator: value => ['alert', 'edit'].includes(value),
  },
  title: {
    type: String,
    default: '',
  },
  description: {
    type: String,
    default: '',
  },
  cancelButtonLabel: {
    type: String,
    default: '',
  },
  confirmButtonLabel: {
    type: String,
    default: '',
  },
  disableConfirmButton: {
    type: Boolean,
    default: false,
  },
  disableClose: {
    type: Boolean,
    default: false,
  },
  isLoading: {
    type: Boolean,
    default: false,
  },
  showCancelButton: {
    type: Boolean,
    default: true,
  },
  showConfirmButton: {
    type: Boolean,
    default: true,
  },
  overflowYAuto: {
    type: Boolean,
    default: false,
  },
  width: {
    type: String,
    default: 'lg',
    validator: value =>
      ['5xl', '4xl', '3xl', '2xl', 'xl', 'lg', 'md', 'sm'].includes(value),
  },
  position: {
    type: String,
    default: 'center',
    validator: value => ['center', 'top'].includes(value),
  },
  // Janela destrutiva (digitar EXCLUIR, escolhas que apagam): tocar fora não fecha, para o que foi
  // escolhido ou digitado não se perder num clique sem querer. Esc e Cancelar continuam fechando.
  closeOnOutsideClick: {
    type: Boolean,
    default: true,
  },
  // Fork #3100: keeps a 16px gap on each side on narrow screens. Off by default, so other dialogs stay as they are.
  mobileMargin: {
    type: Boolean,
    default: false,
  },
  // Fork #4066: the id of the heading inside the slot that names the dialog, for who draws its own title.
  labelledBy: {
    type: String,
    default: '',
  },
});

const emit = defineEmits(['confirm', 'close']);

const { t } = useI18n();

// #3871: o leitor de tela anuncia o título (e a descrição padrão) ao abrir a janela.
// Os ids ficam fixos no <dialog>: id ausente é ignorado pelo leitor de tela, e um
// atributo que muda de valor faz o stub de teleport dos specs recriar o elemento.
const titleId = useId();
const descriptionId = useId();

const dialogRef = ref(null);
const dialogContentRef = ref(null);
const isOpen = ref(false);

const MOBILE_MARGIN_CLASSES = {
  '5xl': 'max-w-[min(64rem,calc(100%-2rem))]',
  '4xl': 'max-w-[min(56rem,calc(100%-2rem))]',
  '3xl': 'max-w-[min(48rem,calc(100%-2rem))]',
  '2xl': 'max-w-[min(42rem,calc(100%-2rem))]',
  xl: 'max-w-[min(36rem,calc(100%-2rem))]',
  lg: 'max-w-[min(32rem,calc(100%-2rem))]',
  md: 'max-w-[min(28rem,calc(100%-2rem))]',
  sm: 'max-w-[min(24rem,calc(100%-2rem))]',
};

const maxWidthClass = computed(() => {
  if (props.mobileMargin) return MOBILE_MARGIN_CLASSES[props.width];
  const classesMap = {
    '5xl': 'max-w-5xl',
    '4xl': 'max-w-4xl',
    '3xl': 'max-w-3xl',
    '2xl': 'max-w-2xl',
    xl: 'max-w-xl',
    lg: 'max-w-lg',
    md: 'max-w-md',
    sm: 'max-w-sm',
  };

  return classesMap[props.width] ?? 'max-w-md';
});

const positionClass = computed(() =>
  props.position === 'top' ? 'dialog-position-top' : ''
);

// #4084: com o Guia na tela, a janela termina onde ele começa. Tocar nele, ou no
// cartão da ligação (#4168), não é tocar fora: o que foi digitado fica.
const NAO_E_FORA = {
  ignore: ['[data-guia-na-tela]', '[data-ligacao-na-frente]'],
};
const doGuia = inject(JANELA_DO_GUIA, false);
const lugarClass = computed(() => [
  guiaOcupaEspaco.value && !doGuia
    ? 'w-[calc(100%-var(--guia-ao-lado,0px))] end-[var(--guia-ao-lado,0px)] bottom-[var(--guia-embaixo,0px)]'
    : 'w-full',
  espacoDoGuia.embaixo &&
    'max-h-[calc(100%-var(--guia-embaixo,0px)-2rem)] overflow-y-auto',
]);

// Com o Guia embaixo a janela encolhe e rola: os botões ficam presos no pé dela.
const rodapeClass = computed(() =>
  espacoDoGuia.embaixo
    ? 'sticky bottom-0 z-10 -mx-6 -mb-6 px-6 py-4 border-t border-n-weak bg-n-solid-2 rounded-b-xl'
    : 'w-full'
);

const open = () => {
  isOpen.value = true;
  dialogRef.value?.showModal();
};

const close = () => {
  emit('close');
  isOpen.value = false;
  dialogRef.value?.close();
};

const requestClose = () => {
  if (!props.disableClose) close();
};

const handleDialogCancel = event => {
  if (event.target !== dialogRef.value) return;

  event.preventDefault();
  requestClose();
};

// Only close if the close event originated from this dialog,
// not from a child dialog (e.g. ProseMirror prompt) bubbling up.
const handleDialogClose = e =>
  e.target === dialogRef.value && isOpen.value && close();

// Only close on click-outside if this dialog is the topmost one.
// If another dialog (e.g. ProseMirror prompt) is open on top, ignore.
const handleClickOutside = () => {
  if (!props.closeOnOutsideClick) return;
  const dialogs = document.querySelectorAll('dialog[open]');
  if (dialogs[dialogs.length - 1] === dialogRef.value) requestClose();
};

const confirm = () => {
  emit('confirm');
};

defineExpose({ open, close });
</script>

<template>
  <TeleportWithDirection to="body">
    <dialog
      ref="dialogRef"
      :data-do-guia="doGuia || undefined"
      class="transition-all duration-300 ease-in-out shadow-xl rounded-xl"
      :class="[
        lugarClass,
        maxWidthClass,
        positionClass,
        overflowYAuto ? 'overflow-y-auto' : 'overflow-visible',
      ]"
      :aria-labelledby="labelledBy || titleId"
      :aria-describedby="descriptionId"
      @close.prevent="handleDialogClose"
      @cancel="handleDialogCancel"
    >
      <OnClickOutside :options="NAO_E_FORA" @trigger="handleClickOutside">
        <form
          ref="dialogContentRef"
          class="flex flex-col w-full h-auto gap-6 p-6 overflow-visible text-start align-middle transition-all duration-300 ease-in-out transform bg-n-alpha-3 backdrop-blur-[100px] shadow-xl rounded-xl"
          @submit.prevent="confirm"
          @click.stop
        >
          <div v-if="title || description" class="flex flex-col gap-2">
            <h3
              :id="titleId"
              class="text-lg font-semibold leading-7 break-words text-balance text-n-slate-12"
            >
              {{ title }}
            </h3>
            <slot name="description">
              <p
                v-if="description"
                :id="descriptionId"
                class="mb-0 text-sm break-words text-n-slate-11"
              >
                {{ description }}
              </p>
            </slot>
          </div>
          <slot v-if="isOpen" />
          <!-- Dialog content will be injected here -->
          <slot name="footer">
            <div
              v-if="showCancelButton || showConfirmButton"
              class="flex items-center justify-between gap-3 max-md:[&>button]:min-h-11"
              :class="rodapeClass"
            >
              <Button
                v-if="showCancelButton"
                variant="faded"
                color="slate"
                :label="cancelButtonLabel || t('DIALOG.BUTTONS.CANCEL')"
                class="w-full"
                type="button"
                :disabled="disableClose"
                @click="requestClose"
              />
              <Button
                v-if="showConfirmButton"
                :color="type === 'edit' ? 'blue' : 'ruby'"
                :label="confirmButtonLabel || t('DIALOG.BUTTONS.CONFIRM')"
                class="w-full"
                :is-loading="isLoading"
                :disabled="disableConfirmButton || isLoading"
                type="submit"
              />
            </div>
          </slot>
        </form>
      </OnClickOutside>
    </dialog>
  </TeleportWithDirection>
</template>

<style scoped>
dialog::backdrop {
  @apply bg-n-alpha-black1 backdrop-blur-[4px];
}

.dialog-position-top {
  margin-top: clamp(2rem, 5vh, 5rem);
  margin-bottom: auto;
}
</style>
