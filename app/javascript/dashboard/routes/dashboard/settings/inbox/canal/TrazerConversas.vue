<script setup>
// #4012 — a parte "Trazer conversas" do canal do Instagram: o que faz mais gente chamar no Direct. Por enquanto, as perguntas
// prontas; o link com QR Code entra no PR seguinte. Ao lado, como a pessoa vê; no celular, essa prévia abre com um toque.
import { computed, ref } from 'vue';
import { onBeforeRouteLeave, onBeforeRouteUpdate } from 'vue-router';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import BotaoDaJornada from '../canais/conectar/BotaoDaJornada.vue';
import PerguntasProntas from './trazer/PerguntasProntas.vue';
import PreviaDoDireto from './trazer/PreviaDoDireto.vue';
import { useQuemMudaOCanal } from './partes/depois24/soPodeVerOCanal';

defineProps({ inbox: { type: Object, required: true } });

const podeMudar = usePermissionGranted('inbox_manage');
const quemMuda = useQuemMudaOCanal();
const previa = ref(null);
const noCelular = computed(() => previa.value && !previa.value.espera);

// Sair com as perguntas mudadas e sem salvar: pergunta antes, para nada se perder.
const cartao = ref(null);
const avisoDeSair = ref(null);
const salvandoAoSair = ref(false);
let decidir = null;
const antesDeSair = (para, de) => {
  if (para.fullPath === de.fullPath || !cartao.value?.pendente) return true;
  decidir?.(false);
  avisoDeSair.value?.open();
  return new Promise(resolve => {
    decidir = resolve;
  });
};
onBeforeRouteLeave(antesDeSair);
onBeforeRouteUpdate(antesDeSair);
const responder = sair => {
  const resolve = decidir;
  decidir = null;
  avisoDeSair.value?.close();
  resolve?.(sair);
};
// Não salvou: fica na tela, onde o cartão diz o que houve.
const salvarESair = async () => {
  const aviso = decidir;
  salvandoAoSair.value = true;
  const salvou = await cartao.value.salvarPendente();
  salvandoAoSair.value = false;
  if (decidir === aviso) responder(salvou);
};
// Fechar a janela (Esc, tocar fora) é ficar.
const aoFecharOAviso = () => {
  if (decidir) responder(false);
};
</script>

<template>
  <div
    class="grid items-start max-w-6xl gap-4 mx-6 lg:gap-6"
    :class="{ 'lg:grid-cols-[minmax(0,1fr)_20rem]': previa }"
    data-trazer-conversas
  >
    <div class="flex flex-col min-w-0 gap-4 lg:gap-6">
      <PerguntasProntas
        ref="cartao"
        v-model:previa="previa"
        :inbox="inbox"
        :pode-mudar="podeMudar"
        :quem-muda="quemMuda"
      />
      <details
        v-if="noCelular"
        class="group rounded-2xl bg-n-solid-1 shadow-sm ring-1 ring-inset ring-n-weak dark:ring-n-slate-6 lg:hidden"
        data-previa-no-celular
      >
        <summary
          class="flex items-center gap-2.5 px-5 text-sm font-semibold list-none cursor-pointer min-h-[3.25rem] rounded-2xl text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11 [&::-webkit-details-marker]:hidden"
        >
          <span class="i-lucide-smartphone size-4" aria-hidden="true" />
          {{ $t('INSTAGRAM_PORTAS.PREVIA.VER_NO_CELULAR') }}
          <span
            class="ms-auto transition-transform i-lucide-chevron-down size-4 group-open:rotate-180"
            aria-hidden="true"
          />
        </summary>
        <PreviaDoDireto class="px-5 pt-1 pb-5" :caixa="inbox" v-bind="previa" />
      </details>
    </div>
    <aside
      v-if="previa"
      class="sticky hidden top-6 lg:block"
      data-previa-ao-lado
    >
      <PreviaDoDireto :caixa="inbox" v-bind="previa" />
    </aside>
    <Dialog
      ref="avisoDeSair"
      type="alert"
      width="md"
      mobile-margin
      :title="$t('INSTAGRAM_PORTAS.PERGUNTAS.SAIR.TITULO')"
      :description="$t('INSTAGRAM_PORTAS.PERGUNTAS.SAIR.APOIO')"
      @close="aoFecharOAviso"
    >
      <template #footer>
        <div class="flex flex-col w-full gap-2 [&>*]:w-full">
          <BotaoDaJornada
            :rotulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.SAIR.SALVAR')"
            :carregando="salvandoAoSair"
            data-salvar-e-sair
            @click="salvarESair"
          />
          <BotaoDaJornada
            secundario
            :rotulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.SAIR.FICAR')"
            data-continuar-aqui
            @click="responder(false)"
          />
          <button
            type="button"
            class="px-5 text-base font-semibold rounded-xl min-h-12 text-n-slate-11 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            data-sair-sem-salvar
            @click="responder(true)"
          >
            {{ $t('INSTAGRAM_PORTAS.PERGUNTAS.SAIR.DESCARTAR') }}
          </button>
        </div>
      </template>
    </Dialog>
  </div>
</template>
