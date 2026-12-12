<script setup>
// #3669 — o aviso da Meta sobre a pergunta da pesquisa no WhatsApp: em que pé está e o que fazer. Em análise ou
// recusada, ele fica logo abaixo da chave (a chave ligada não quer dizer que a pesquisa está indo).
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import NextButton from 'dashboard/components-next/button/Button.vue';
import { SITUACAO_DO_MODELO } from './mensagensDoCanal';

const props = defineProps({
  avisoDoModelo: { type: String, required: true },
  // Recusada: o botão "Trocar a pergunta" abre o editor ali mesmo.
  podeTrocar: { type: Boolean, default: false },
  // Com o editor aberto, o botão some (ela já está trocando); o texto continua o de quem pode trocar.
  editando: { type: Boolean, default: false },
  // #3770: recusada, o motivo que a Meta deu (motivoDaRecusa): { chave } ou { palavras }; null sem motivo.
  motivo: { type: Object, default: null },
});
const emit = defineEmits(['lerDeNovo', 'trocar']);
const { t } = useI18n();
const NS = 'HORARIO_DO_CANAL.PARTE.PESQUISA';
const recusado = computed(
  () => props.avisoDoModelo === SITUACAO_DO_MODELO.RECUSADO
);
// O título diz em que pé está; SEM_MODELO e LENDO ficam com o título geral.
const TITULO_PROPRIO = ['EM_ANALISE', 'RECUSADO', 'APROVADO', 'SEM_LEITURA'];
// Recusada para quem só vê: o texto diz quem troca a pergunta, em vez de mandar trocar.
const texto = computed(() =>
  recusado.value && !props.podeTrocar
    ? t(`${NS}.META.RECUSADO_SO_VER`)
    : // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      t(`${NS}.META.${props.avisoDoModelo}`)
);
// O motivo vem logo abaixo do título: o que a Meta não aceitou e o que trocar.
const textoDoMotivo = computed(() => {
  if (!recusado.value || !props.motivo) return '';
  if (props.motivo.palavras) {
    return t(`${NS}.META.MOTIVO_PALAVRAS`, { motivo: props.motivo.palavras });
  }
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return t(`${NS}.META.MOTIVO_${props.motivo.chave}`);
});
const titulo = computed(() =>
  TITULO_PROPRIO.includes(props.avisoDoModelo)
    ? // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      t(`${NS}.META.TITULO_${props.avisoDoModelo}`)
    : t(`${NS}.META.TITULO`)
);
</script>

<template>
  <div
    class="flex items-start gap-3 p-4 rounded-xl"
    :class="
      recusado
        ? 'bg-n-amber-2 ring-1 ring-inset ring-n-amber-6'
        : 'bg-n-blue-2 ring-1 ring-inset ring-n-blue-6'
    "
    role="status"
    :data-aviso-do-modelo="avisoDoModelo"
  >
    <span
      class="grid shrink-0 rounded-lg size-8 place-items-center bg-n-solid-1"
      :class="recusado ? 'text-n-amber-11' : 'text-n-blue-11'"
      aria-hidden="true"
    >
      <span
        class="size-4"
        :class="recusado ? 'i-lucide-triangle-alert' : 'i-lucide-info'"
      />
    </span>
    <div class="flex flex-col gap-0.5 min-w-0">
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
      <p class="m-0 text-sm text-n-slate-11">
        {{ texto }}
      </p>
      <button
        v-if="avisoDoModelo === 'SEM_LEITURA'"
        type="button"
        data-ler-de-novo
        class="inline-flex items-center self-start px-1 text-sm font-semibold underline rounded-md min-h-11 underline-offset-4 text-n-blue-11 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="emit('lerDeNovo')"
      >
        {{ t(`${NS}.META.LER_DE_NOVO`) }}
      </button>
      <NextButton
        v-if="recusado && podeTrocar && !editando"
        data-trocar-a-pergunta
        :label="t(`${NS}.META.TROCAR`)"
        class="self-start mt-2 min-h-11"
        @click="emit('trocar')"
      />
    </div>
  </div>
</template>
