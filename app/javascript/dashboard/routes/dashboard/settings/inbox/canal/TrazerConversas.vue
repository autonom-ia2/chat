<script setup>
// #4012 — a parte "Trazer conversas" do canal do Instagram: o que faz mais gente chamar no Direct, as perguntas prontas e o
// link com QR Code. Ao lado, como a pessoa vê; no celular, essa prévia abre com um toque.
import { computed, nextTick, ref, watch } from 'vue';
import { onBeforeRouteLeave, onBeforeRouteUpdate } from 'vue-router';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import BotaoDaJornada from '../canais/conectar/BotaoDaJornada.vue';
import ArrobaMudou from './trazer/ArrobaMudou.vue';
import LinkDoDireto from './trazer/LinkDoDireto.vue';
import PerguntasProntas from './trazer/PerguntasProntas.vue';
import PreviaDoDireto from './trazer/PreviaDoDireto.vue';
import { useLinkDoDireto } from './trazer/useLinkDoDireto';
import { useQuemMudaOCanal } from './partes/depois24/soPodeVerOCanal';

const props = defineProps({ inbox: { type: Object, required: true } });

const podeMudar = usePermissionGranted('inbox_manage');
const quemMuda = useQuemMudaOCanal();
const previaDasPerguntas = ref(null);
const paraOLink = ref(null);

const caiu = computed(() => Boolean(props.inbox.reauthorization_required));
const {
  link,
  naoAbriu,
  abrindo,
  copiado,
  naoCopiou,
  abrir,
  copiar,
  levou,
  salvarMensagem,
  trocou,
} = useLinkDoDireto({ caixaId: () => props.inbox.id });
// Entraram de novo: o Instagram volta a dizer qual é o @.
watch(caiu, abrir);
const arroba = computed(() => link.value?.endereco?.split('/').at(-1) || '');
const mudouOArroba = computed(() =>
  Boolean(link.value?.antigo && podeMudar.value && !caiu.value)
);

// Mudando a mensagem do link, a prévia mostra quem chega por ele.
const rascunho = ref(null);
const previa = computed(() => {
  if (rascunho.value === null) return previaDasPerguntas.value;
  return {
    perguntas: previaDasPerguntas.value?.perguntas || [],
    agente: link.value?.agente || '',
    mensagem: rascunho.value,
  };
});
const noCelular = computed(() => previa.value && !previa.value.espera);

const cartao = ref(null);
const cartaoDoLink = ref(null);
// O botão tocado some quando dá certo: o foco do teclado segue para o cartão do link.
const levarOFocoAoLink = async () => {
  await nextTick();
  cartaoDoLink.value?.focar();
};
const abrirOLink = async () => {
  await abrir();
  if (!naoAbriu.value) levarOFocoAoLink();
};
const trocouOLink = async () => {
  const deu = await trocou();
  if (deu) levarOFocoAoLink();
  return deu;
};

// Sair com algo mudado e sem salvar: pergunta antes, para nada se perder.
const pendencias = () =>
  [
    cartao.value?.pendente && {
      textos: 'PERGUNTAS.SAIR',
      salvar: () => cartao.value.salvarPendente(),
    },
    cartaoDoLink.value?.pendente() && {
      textos: 'LINK.SAIR',
      salvar: () => cartaoDoLink.value.salvarPendente(),
    },
  ].filter(Boolean);
const textosDeSair = ref('PERGUNTAS.SAIR');
const avisoDeSair = ref(null);
const salvandoAoSair = ref(false);
let decidir = null;
const antesDeSair = (para, de) => {
  const [primeira] = pendencias();
  if (para.fullPath === de.fullPath || !primeira) return true;
  textosDeSair.value = primeira.textos;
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
  const resultados = await Promise.all(pendencias().map(p => p.salvar()));
  const salvou = resultados.every(Boolean);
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
    <ArrobaMudou
      v-if="mudouOArroba"
      class="lg:col-span-full"
      :link="link"
      :arroba="arroba"
      :copiado="copiado"
      :nao-copiou="naoCopiou"
      :trocou="trocouOLink"
      @copiar="copiar"
      @baixou="levou"
    />
    <div class="flex flex-col min-w-0 gap-4 lg:gap-6">
      <PerguntasProntas
        ref="cartao"
        v-model:previa="previaDasPerguntas"
        v-model:para-o-link="paraOLink"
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
      <LinkDoDireto
        ref="cartaoDoLink"
        v-model:rascunho="rascunho"
        :link="link"
        :arroba="arroba"
        :nao-abriu="naoAbriu"
        :abrindo="abrindo"
        :copiado="copiado"
        :nao-copiou="naoCopiou"
        :pode-mudar="podeMudar && !caiu"
        :da-vez="Boolean(paraOLink?.daVez && !mudouOArroba)"
        :recado="paraOLink?.recado || ''"
        :salvar="salvarMensagem"
        @copiar="copiar"
        @baixou="levou"
        @abrir="abrirOLink"
      />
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
      :title="$t(`INSTAGRAM_PORTAS.${textosDeSair}.TITULO`)"
      :description="$t(`INSTAGRAM_PORTAS.${textosDeSair}.APOIO`)"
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
