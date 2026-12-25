<script setup>
import { computed, nextTick, ref, useId, useTemplateRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import { ETAPAS, useAnexarPdf } from '../../carteira/useAnexarPdf';
import { useLeituraDemorada } from '../../carteira/useLeituraDemorada';
import { useTextosDoSeguro } from '../../carteira/useTextosDoSeguro';
import DialogoDeConfirmacao from './DialogoDeConfirmacao.vue';
import EscolherPdf from './EscolherPdf.vue';
import OQueMudou from './OQueMudou.vue';
import SoltarPdf from './SoltarPdf.vue';
import VerPdfEscolhido from './VerPdfEscolhido.vue';

// #2897 — guardar o PDF de um seguro. Sem PDF antes é um passo só: a pessoa
// solta (ou escolhe) o arquivo e ele já é guardado. Um PDF por seguro: quando
// já há um, escolher o arquivo abre a pergunta "Trocar o PDF deste seguro?",
// porque o que está guardado sai e não volta. Nada é lido do PDF. Arquivo
// grande demais nem é enviado; se o servidor recusa (não é PDF), a frase
// aparece aqui e a pessoa escolhe outro. Quem abriu recebe `guardado` com o
// seguro como ficou e se ele já tinha PDF antes (`tinhaPdf`: sem isso não há o
// que desfazer).
//
// #2899 (E6.2) — na conta com a leitura de PDF liberada (o resumo da carteira
// diz `leituraDePdf`), o PDF é lido antes de guardar e a pessoa vê o que mudou
// (OQueMudou.vue): "Guardar" leva os campos escolhidos, "Manter o cadastro
// como está" guarda só o PDF. Sem a leitura, nada aqui fala de leitura (decisão D4).
// A cada etapa nova (lendo, o que mudou), o foco vai ao título dela.
// #4066 — um título só por etapa, com o X ao lado em todas elas. Na comparação,
// os botões ficam presos no pé e só os campos rolam. O azul é o que a pessoa
// está fazendo: com algo escolhido, "Guardar"; sem nada, "Manter o cadastro
// como está", que aí é o único.
// #4222 — o PDF que a leitura disse que não é uma apólice vira uma pergunta, com
// "Ver PDF": a pessoa diz que é, e ele é guardado, ou escolhe outro. A troca já
// foi confirmada: escolher outro não pergunta de novo.
const props = defineProps({
  fonte: { type: Object, required: true },
});
const emit = defineEmits(['guardado']);

const ARQUIVO_DE_EXEMPLO = { name: 'apolice-de-exemplo.pdf' };

const { t } = useI18n();
const tp = (chave, valores) =>
  t(`RELACIONAMENTOS_CARTEIRA.PDF.${chave}`, valores);
const textos = useTextosDoSeguro();
const dialogo = useTemplateRef('dialogo');
const dialogoDeTroca = useTemplateRef('dialogoDeTroca');
const tituloNaTela = useTemplateRef('tituloNaTela');
const lendoNaTela = useTemplateRef('lendoNaTela');
const perguntaNaTela = useTemplateRef('perguntaNaTela');
const idDoTitulo = useId();
const pdf = useAnexarPdf(props.fonte);
// O arquivo escolhido para entrar no lugar do que está guardado, à espera do
// "Trocar o PDF".
const paraTrocar = ref(null);
// A conta lê PDF? Só com `leituraDePdf: true` no resumo; na dúvida, não.
const lePdf = ref(false);
// Quem abriu por último é quem responde: a resposta de uma abertura antiga não
// mexe na tela de outro seguro.
let pergunta = 0;

const perguntarSeLe = async () => {
  pergunta += 1;
  const minha = pergunta;
  let le = false;
  try {
    le = (await props.fonte.resumo())?.leituraDePdf === true;
  } catch {
    le = false;
  }
  if (minha === pergunta) lePdf.value = le;
};

const tinhaPdf = computed(() => Boolean(pdf.seguro.value?.temPdf));
const demorando = useLeituraDemorada(() => pdf.etapa.value === ETAPAS.LENDO);
const fraseDeOcupado = computed(() => {
  if (pdf.guardando.value) return tp('GUARDANDO');
  return tp(demorando.value ? 'AINDA_LENDO' : 'LENDO');
});
const ocupado = computed(
  () => pdf.guardando.value || pdf.etapa.value === ETAPAS.LENDO
);
const comparando = computed(
  () => !ocupado.value && pdf.etapa.value === ETAPAS.MUDOU
);
const temEscolha = computed(() => pdf.escolhidos.value.length > 0);
const titulo = computed(() => {
  if (!pdf.seguro.value) return '';
  if (comparando.value) return tp('MUDOU.TITULO');
  return tp(tinhaPdf.value ? 'TITULO_OUTRO' : 'TITULO', {
    tipo: textos.tipo(pdf.seguro.value),
  });
});

watch(
  () => pdf.etapa.value,
  async () => {
    await nextTick();
    (lendoNaTela.value ?? perguntaNaTela.value ?? tituloNaTela.value)?.focus();
  }
);

const terminar = guardado => {
  if (!guardado) return;
  emit('guardado', { seguro: guardado, tinhaPdf: tinhaPdf.value });
  dialogo.value?.close();
};

const guardar = async arquivo => {
  const comLeitura = lePdf.value;
  if (paraTrocar.value) dialogoDeTroca.value?.fechar();
  terminar(await (comLeitura ? pdf.ler(arquivo) : pdf.guardar(arquivo)));
};

const guardarSemLer = async () =>
  terminar(await pdf.guardar(pdf.naoLido.value));

const guardarEmDuvida = async () => terminar(await pdf.guardarEmDuvida());
const escolherOutro = arquivo => {
  if (pdf.conferir(arquivo)) guardar(arquivo);
};

const guardarLido = async usar => terminar(await pdf.guardarLido(usar));

const aoEscolher = arquivo => {
  if (!tinhaPdf.value) {
    guardar(arquivo);
    return;
  }
  // O arquivo que não cabe já diz por quê: não chega a perguntar pela troca.
  if (!pdf.conferir(arquivo)) return;
  paraTrocar.value = arquivo;
  dialogoDeTroca.value?.abrir();
};

defineExpose({
  abrir: seguro => {
    pdf.comecar(seguro);
    paraTrocar.value = null;
    lePdf.value = false;
    perguntarSeLe();
    dialogo.value?.open();
  },
});
</script>

<template>
  <!-- O rodapé é daqui: preso no pé, com a coluna que cabe na tela (a altura
       que o <dialog> deixa, menos a margem de dentro). Em tela muito baixa, o
       diálogo inteiro rola. -->
  <Dialog
    ref="dialogo"
    width="lg"
    overflow-y-auto
    :labelled-by="idDoTitulo"
    :show-cancel-button="false"
    :show-confirm-button="false"
  >
    <div
      data-carteira="guardar-pdf"
      class="flex flex-col"
      :class="{
        'max-h-[max(26rem,calc(100dvh-5.5rem-var(--guia-embaixo,0px)))]':
          comparando,
      }"
    >
      <div class="flex items-start justify-between gap-3">
        <h3
          :id="idDoTitulo"
          ref="tituloNaTela"
          tabindex="-1"
          data-relacionamentos="titulo-do-dialogo"
          class="m-0 text-lg font-semibold leading-7 outline-none text-n-slate-12"
        >
          {{ titulo }}
        </h3>
        <button
          type="button"
          data-carteira="fechar-dialogo"
          :aria-label="tp('FECHAR')"
          class="inline-flex items-center justify-center p-0 -my-2 bg-transparent border-0 -me-3 rounded-xl size-11 shrink-0 text-n-slate-11 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
          @click="dialogo?.close()"
        >
          <span class="i-lucide-x size-5" aria-hidden="true" />
        </button>
      </div>
      <p
        v-if="ocupado"
        ref="lendoNaTela"
        tabindex="-1"
        data-carteira="guardando-pdf"
        role="status"
        aria-busy="true"
        class="p-8 mt-5 mb-0 text-lg text-center border rounded-3xl border-n-weak bg-n-solid-1 text-n-slate-12"
      >
        <span
          v-if="!pdf.guardando.value"
          aria-hidden="true"
          class="block mx-auto mb-3 i-lucide-loader-circle size-6 text-n-blue-11 animate-spin motion-reduce:animate-none"
        />
        {{ fraseDeOcupado }}
      </p>
      <template v-else-if="comparando">
        <OQueMudou
          :mudancas="pdf.mudancas.value"
          :escolhidos="pdf.escolhidos.value"
          :outra-apolice="pdf.outraApolice.value"
          @trocar="pdf.trocarEscolha"
        />
        <div
          data-carteira="rodape-do-dialogo"
          class="flex flex-col gap-3 px-6 pt-3 pb-6 -mx-6 -mt-px -mb-6 border-t shrink-0 rounded-b-xl border-n-weak dark:border-n-strong bg-n-solid-2 sm:flex-row sm:flex-wrap"
        >
          <p
            v-if="pdf.erro.value"
            role="alert"
            data-carteira="erro-pdf"
            class="m-0 text-base sm:w-full text-n-ruby-11"
          >
            {{ t(pdf.erro.value) }}
          </p>
          <Button
            v-if="temEscolha"
            size="lg"
            type="button"
            data-carteira="guardar-o-que-mudou"
            :label="tp('MUDOU.GUARDAR')"
            @click="guardarLido(pdf.escolhidos.value)"
          />
          <Button
            :color="temEscolha ? 'slate' : 'blue'"
            :variant="temEscolha ? 'faded' : 'solid'"
            size="lg"
            type="button"
            data-carteira="manter-como-esta"
            :label="tp('MUDOU.MANTER')"
            @click="guardarLido([])"
          />
        </div>
      </template>
      <div
        v-else-if="pdf.emDuvida.value"
        data-carteira="pdf-em-duvida"
        class="flex flex-col gap-6 mt-5"
      >
        <div class="flex flex-col gap-2">
          <h4
            ref="perguntaNaTela"
            tabindex="-1"
            class="m-0 text-xl font-semibold outline-none text-n-slate-12"
          >
            {{ tp('DUVIDA.TITULO') }}
          </h4>
          <p class="m-0 text-base text-n-slate-11">
            {{ tp('DUVIDA.APOIO') }}
          </p>
          <VerPdfEscolhido :arquivo="pdf.emDuvida.value" />
        </div>
        <p
          v-if="pdf.erro.value"
          role="alert"
          data-carteira="erro-pdf"
          class="m-0 text-base text-n-ruby-11"
        >
          {{ t(pdf.erro.value) }}
        </p>
        <div class="flex flex-col gap-3 sm:flex-row">
          <Button
            size="lg"
            type="button"
            data-carteira="e-a-apolice"
            :label="tp('DUVIDA.GUARDAR')"
            @click="guardarEmDuvida"
          />
          <EscolherPdf
            :rotulo="t('RELACIONAMENTOS_CARTEIRA.DE_FORA.OUTRO_ARQUIVO')"
            @arquivo="escolherOutro"
          />
        </div>
      </div>
      <div v-else class="flex flex-col gap-5 mt-5">
        <SoltarPdf
          v-if="!pdf.podeTentarDeNovo.value"
          :apoio="tp(tinhaPdf ? 'APOIO_OUTRO' : lePdf ? 'APOIO_LER' : 'APOIO')"
          @arquivo="aoEscolher"
        />
        <p
          v-if="pdf.erro.value"
          role="alert"
          data-carteira="erro-pdf"
          class="m-0 text-base text-n-ruby-11"
        >
          {{ t(pdf.erro.value) }}
        </p>
        <Button
          v-if="pdf.podeTentarDeNovo.value"
          size="lg"
          type="button"
          class="self-start"
          data-carteira="tentar-guardar-pdf"
          :label="t('RELACIONAMENTOS.COMUM.TENTAR_DE_NOVO')"
          @click="guardarLido([])"
        />
        <Button
          v-if="pdf.podeTentarDeNovo.value"
          link
          size="lg"
          type="button"
          class="self-start -my-2 min-h-11"
          data-carteira="escolher-outro-pdf"
          :label="t('RELACIONAMENTOS_CARTEIRA.DE_FORA.OUTRO_ARQUIVO')"
          @click="pdf.comecar(pdf.seguro.value)"
        />
        <button
          v-if="pdf.naoLido.value"
          type="button"
          data-carteira="guardar-sem-ler"
          class="self-start p-0 text-base font-medium underline bg-transparent border-0 rounded-lg min-h-11 text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
          @click="guardarSemLer"
        >
          {{ tp('GUARDAR_SEM_LER') }}
        </button>
        <button
          v-if="fonte.usaDemo"
          type="button"
          data-carteira="usar-exemplo"
          class="self-start p-0 text-sm underline bg-transparent border-0 rounded-lg min-h-11 text-n-slate-11 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
          @click="aoEscolher(ARQUIVO_DE_EXEMPLO)"
        >
          {{ tp('USAR_EXEMPLO') }}
        </button>
      </div>
    </div>
  </Dialog>
  <DialogoDeConfirmacao
    ref="dialogoDeTroca"
    marca="trocar-pdf"
    :titulo="tp('TROCAR.TITULO')"
    :aviso="tp('TROCAR.AVISO')"
    :confirmar="tp('TROCAR.CONFIRMAR')"
    :voltar="tp('TROCAR.VOLTAR')"
    :ocupado="pdf.guardando.value"
    @confirmar="guardar(paraTrocar)"
    @fechou="paraTrocar = null"
  />
</template>
