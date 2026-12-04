<script setup>
import { ref, onMounted, onUnmounted, nextTick } from 'vue';
import WootSnackbar from './Snackbar.vue';
import { emitter } from 'shared/helpers/mitt';
import { useI18n } from 'vue-i18n';
import { useTelaDeConversa } from 'dashboard/components-next/sidebar/useTelaDeConversa';

const props = defineProps({
  duration: {
    type: Number,
    default: 2500,
  },
});

// O balão é quem recebe os atributos de fora, não a região do leitor de tela.
defineOptions({ inheritAttrs: false });

const { t } = useI18n();
// #2206 — no celular (abaixo de sm), o aviso fica embaixo, acima do botão flutuante do menu. Na conversa aberta
// o botão não existe e embaixo está a caixa de resposta: lá o aviso continua no topo.
const telaDeConversa = useTelaDeConversa();

const snackMessages = ref([]);
const snackbarContainer = ref(null);

const showPopover = () => {
  try {
    const el = snackbarContainer.value;
    if (el?.matches(':popover-open')) {
      el.hidePopover();
    }
    el?.showPopover();
  } catch (e) {
    // ignore
  }
};

const onNewToastMessage = ({ message: originalMessage, action }) => {
  const message = action?.usei18n ? t(originalMessage) : originalMessage;
  const duration = action?.duration || props.duration;

  snackMessages.value.push({
    key: Date.now(),
    message,
    action,
  });

  nextTick(showPopover);

  setTimeout(() => {
    snackMessages.value.shift();
  }, duration);
};

onMounted(() => {
  emitter.on('newToastMessage', onNewToastMessage);
});

onUnmounted(() => {
  emitter.off('newToastMessage', onNewToastMessage);
});
</script>

<template>
  <!-- O leitor de tela só anuncia o texto que entra numa região que já estava na página: o balão nasce e some. -->
  <p role="status" class="sr-only">
    {{ snackMessages.at(-1)?.message }}
  </p>
  <div
    v-bind="$attrs"
    ref="snackbarContainer"
    popover="manual"
    :class="
      telaDeConversa ? 'top-4' : 'top-auto bottom-20 sm:top-4 sm:bottom-auto'
    "
    class="fixed left-1/2 -translate-x-1/2 max-w-[25rem] w-[calc(100%-2rem)] text-center bg-transparent border-0 p-0 m-0 outline-none overflow-visible"
  >
    <transition-group name="toast-fade" tag="div">
      <WootSnackbar
        v-for="snackMessage in snackMessages"
        :key="snackMessage.key"
        :message="snackMessage.message"
        :action="snackMessage.action"
      />
    </transition-group>
  </div>
</template>
