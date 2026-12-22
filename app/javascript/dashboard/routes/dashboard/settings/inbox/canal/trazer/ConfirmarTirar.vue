<script setup>
// #4012 — a pergunta antes de tirar as perguntas prontas do Instagram. Com `perguntas`, mostra quais saem.
import { ref } from 'vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import BotaoDaJornada from '../../canais/conectar/BotaoDaJornada.vue';
import ListaDePerguntas from './ListaDePerguntas.vue';

defineProps({
  perguntas: { type: Array, default: () => [] },
  tirando: { type: Boolean, default: false },
  // Trocaram por fora com a janela aberta: a lista já é a nova, e a pessoa confirma de novo.
  mudaram: { type: Boolean, default: false },
});
const emit = defineEmits(['tirar']);

const janela = ref(null);
defineExpose({
  open: () => janela.value?.open(),
  close: () => janela.value?.close(),
});
</script>

<template>
  <Dialog
    ref="janela"
    width="md"
    mobile-margin
    :title="$t('INSTAGRAM_PORTAS.PERGUNTAS.TIRANDO.TITULO')"
    :description="$t('INSTAGRAM_PORTAS.PERGUNTAS.TIRANDO.TEXTO')"
  >
    <div v-if="perguntas.length" class="flex flex-col gap-3" data-as-que-saem>
      <p
        v-if="mudaram"
        class="m-0 text-sm leading-relaxed text-n-slate-12 text-pretty"
        role="alert"
        data-mudaram
      >
        {{ $t('INSTAGRAM_PORTAS.PERGUNTAS.AINDA_LA.MUDARAM') }}
      </p>
      <p class="m-0 text-sm font-medium text-n-slate-12">
        {{ $t('INSTAGRAM_PORTAS.PERGUNTAS.COMPARAR.AGORA') }}
      </p>
      <ListaDePerguntas pequena :perguntas="perguntas" />
    </div>
    <template #footer>
      <div class="flex flex-col w-full gap-2 [&>*]:w-full">
        <BotaoDaJornada
          :rotulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.TIRANDO.DEIXAR')"
          :disabled="tirando"
          data-deixar
          @click="janela?.close()"
        />
        <BotaoDaJornada
          secundario
          :rotulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.TIRAR')"
          :carregando="tirando"
          data-confirmar-tirar
          @click="emit('tirar')"
        />
      </div>
    </template>
  </Dialog>
</template>
