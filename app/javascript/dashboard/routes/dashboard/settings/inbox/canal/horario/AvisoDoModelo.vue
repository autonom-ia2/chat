<script setup>
// #3669 — o aviso da Meta sobre a pergunta da pesquisa no WhatsApp: em que pé está e o que fazer. Em análise ou
// recusada, ele fica logo abaixo da chave (a chave ligada não quer dizer que a pesquisa está indo).
// #3770 — recusada: o motivo da Meta logo abaixo do título (o que trocar), a pergunta pronta em um toque e "Trocar a
// pergunta" para escrever outra. Quem só vê lê o motivo como descrição, sem ordem.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import NextButton from 'dashboard/components-next/button/Button.vue';
import { SITUACAO_DO_MODELO } from './mensagensDoCanal';

const props = defineProps({
  avisoDoModelo: { type: String, required: true },
  // Recusada: o botão "Trocar a pergunta" abre o editor ali mesmo.
  podeTrocar: { type: Boolean, default: false },
  // Com o editor aberto, os botões somem (ela já está trocando); o texto continua o de quem pode trocar.
  editando: { type: Boolean, default: false },
  // Recusada, o motivo que a Meta deu (motivoDaRecusa): { chave } ou { palavras }; null sem motivo.
  motivo: { type: Object, default: null },
  // A pergunta pronta que dá para mandar num toque ('' quando a recusada já é ela).
  sugerida: { type: String, default: '' },
  // A pergunta pronta está indo para a Meta.
  enviando: { type: Boolean, default: false },
});
const emit = defineEmits(['lerDeNovo', 'trocar', 'usarSugerida']);
const { t } = useI18n();
const NS = 'HORARIO_DO_CANAL.PARTE.PESQUISA';
const recusado = computed(
  () => props.avisoDoModelo === SITUACAO_DO_MODELO.RECUSADO
);
const comBotoes = computed(
  () => recusado.value && props.podeTrocar && !props.editando
);
// O título diz em que pé está; SEM_MODELO e LENDO ficam com o título geral.
const TITULO_PROPRIO = ['EM_ANALISE', 'RECUSADO', 'APROVADO', 'SEM_LEITURA'];
const titulo = computed(() =>
  TITULO_PROPRIO.includes(props.avisoDoModelo)
    ? // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      t(`${NS}.META.TITULO_${props.avisoDoModelo}`)
    : t(`${NS}.META.TITULO`)
);

// O motivo: quem escreve de novo lê o que trocar; quem só vê, ou tem a pergunta pronta, lê só o que aconteceu (o
// caminho é o botão, nada de "escreva" concorrendo com ele). A Twilio explica em inglês: a tela diz em português e a
// frase dela fica atrás de um link.
const comPronta = computed(() => comBotoes.value && !!props.sugerida);
const sufixo = computed(() =>
  props.podeTrocar && !comPronta.value ? '' : '_SO_VER'
);
const textoDoMotivo = computed(() => {
  if (!recusado.value || !props.motivo) return '';
  const chave = props.motivo.palavras ? 'PALAVRAS' : props.motivo.chave;
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return t(`${NS}.META.MOTIVO_${chave}${sufixo.value}`);
});
const verOriginal = ref(false);

// O que fazer: com a pergunta pronta, aponta para ela; com o motivo, o que acontece depois de salvar; sem ele, o de
// sempre.
const texto = computed(() => {
  if (recusado.value && !props.podeTrocar) {
    return t(`${NS}.META.RECUSADO_SO_VER`);
  }
  if (comPronta.value) return t(`${NS}.META.RECUSADO_COM_PRONTA`);
  if (recusado.value && textoDoMotivo.value) {
    return t(`${NS}.META.RECUSADO_COM_MOTIVO`);
  }
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return t(`${NS}.META.${props.avisoDoModelo}`);
});
</script>

<template>
  <div
    class="flex items-start gap-3 p-4 rounded-xl"
    :class="
      recusado
        ? 'bg-n-amber-2 ring-1 ring-inset ring-n-amber-6'
        : 'bg-n-blue-2 ring-1 ring-inset ring-n-blue-6'
    "
    :data-aviso-do-modelo="avisoDoModelo"
  >
    <span
      class="grid shrink-0 rounded-lg size-8 place-items-center bg-n-solid-1 ring-1 ring-inset"
      :class="
        recusado
          ? 'text-n-amber-11 ring-n-amber-6'
          : 'text-n-blue-11 ring-n-blue-6'
      "
      aria-hidden="true"
    >
      <span
        class="size-4"
        :class="recusado ? 'i-lucide-triangle-alert' : 'i-lucide-info'"
      />
    </span>
    <div class="flex flex-col flex-1 gap-1 min-w-0">
      <div role="status" class="flex flex-col gap-1">
        <p class="m-0 text-base font-semibold text-n-slate-12">
          {{ titulo }}
        </p>
        <p
          v-if="textoDoMotivo"
          class="m-0 text-sm text-n-slate-12"
          data-motivo-da-recusa
        >
          {{ textoDoMotivo }}
        </p>
      </div>
      <template v-if="recusado && motivo?.palavras">
        <button
          type="button"
          data-ver-original
          :aria-expanded="verOriginal"
          class="inline-flex items-center self-start gap-1 -mx-1 px-1 text-sm font-semibold rounded-md min-h-11 text-n-blue-11 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="verOriginal = !verOriginal"
        >
          <span
            class="transition-transform i-lucide-chevron-right size-4"
            :class="verOriginal ? 'rotate-90' : ''"
            aria-hidden="true"
          />
          {{ t(`${NS}.META.VER_ORIGINAL`) }}
        </button>
        <p
          v-if="verOriginal"
          lang="en"
          class="m-0 mb-2 text-sm italic text-n-slate-11"
          data-original-da-meta
        >
          “{{ motivo.palavras }}”
        </p>
      </template>
      <p class="m-0 text-sm text-n-slate-11" data-o-que-fazer>
        {{ texto }}
      </p>
      <div
        v-if="comPronta"
        class="flex flex-col gap-1 p-3 mt-1 rounded-lg bg-n-solid-1 ring-1 ring-inset ring-n-weak"
        data-pergunta-pronta
      >
        <span class="text-sm font-medium text-n-slate-11">
          {{ t(`${NS}.META.PERGUNTA_PRONTA`) }}
        </span>
        <span class="text-sm text-n-slate-12">“{{ sugerida }}”</span>
      </div>
      <button
        v-if="avisoDoModelo === 'SEM_LEITURA'"
        type="button"
        data-ler-de-novo
        class="inline-flex items-center self-start px-1 text-sm font-semibold underline rounded-md min-h-11 underline-offset-4 text-n-blue-11 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="emit('lerDeNovo')"
      >
        {{ t(`${NS}.META.LER_DE_NOVO`) }}
      </button>
      <div v-if="comBotoes" class="flex flex-wrap gap-2 mt-2">
        <NextButton
          v-if="sugerida"
          data-usar-pergunta-pronta
          :label="t(`${NS}.META.USAR_PRONTA`)"
          :is-loading="enviando"
          class="min-h-11"
          @click="emit('usarSugerida')"
        />
        <NextButton
          data-trocar-a-pergunta
          :label="
            sugerida ? t(`${NS}.META.ESCREVER_OUTRA`) : t(`${NS}.META.TROCAR`)
          "
          :disabled="enviando"
          :variant="sugerida ? 'faded' : 'solid'"
          :color="sugerida ? 'slate' : 'blue'"
          class="min-h-11"
          @click="emit('trocar')"
        />
      </div>
    </div>
  </div>
</template>
