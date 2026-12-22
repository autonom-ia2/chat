<script setup>
// #4012 — a pergunta antes de tirar as perguntas prontas do Instagram. Com `perguntas`, mostra quais saem.
import { nextTick, ref, watch } from 'vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import BotaoDaJornada from '../../canais/conectar/BotaoDaJornada.vue';
import ListaDePerguntas from './ListaDePerguntas.vue';

const props = defineProps({
  perguntas: { type: Array, default: () => [] },
  tirando: { type: Boolean, default: false },
  // Trocaram por fora com a janela aberta: a lista já é a nova, e a pessoa confirma de novo.
  mudaram: { type: Boolean, default: false },
});
const emit = defineEmits(['tirar']);

const janela = ref(null);
const deixar = ref(null);
// O botão tocado ficou desligado durante a espera: o foco vai para o que não tira nada.
watch(
  () => props.mudaram && props.perguntas,
  async outras => {
    await nextTick();
    if (outras) deixar.value?.$el.focus();
  }
);
// Abrir a que já está aberta dá erro em navegador antigo.
const aberta = ref(false);
const abrir = () => {
  if (!aberta.value) janela.value?.open();
  aberta.value = true;
};
defineExpose({
  open: abrir,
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
    @close="aberta = false"
  >
    <div v-if="perguntas.length" class="flex flex-col gap-3" data-as-que-saem>
      <p
        v-if="mudaram"
        class="flex items-start gap-2 p-3 m-0 text-sm leading-relaxed rounded-xl bg-n-amber-2 ring-1 ring-inset ring-n-amber-6 text-n-slate-12"
        role="alert"
        data-mudaram
      >
        <span
          class="mt-0.5 i-lucide-triangle-alert size-4 shrink-0 text-n-amber-11"
          aria-hidden="true"
        />
        <span class="min-w-0 text-pretty">
          {{ $t('INSTAGRAM_PORTAS.PERGUNTAS.AINDA_LA.MUDARAM') }}
        </span>
      </p>
      <p class="m-0 text-sm font-medium text-n-slate-12">
        {{ $t('INSTAGRAM_PORTAS.PERGUNTAS.COMPARAR.AGORA') }}
      </p>
      <ListaDePerguntas pequena :perguntas="perguntas" />
    </div>
    <template #footer>
      <div class="flex flex-col w-full gap-2 [&>*]:w-full">
        <BotaoDaJornada
          ref="deixar"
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
