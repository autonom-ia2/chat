<script setup>
// #3669 (telas 21 e 33) — por onde sai a resposta, nas três situações. A do meio é a desta parte: fica em destaque quando o
// celular responde, e diz que só saem as mensagens prontas que o WhatsApp cobra quando ele está desligado (#3831).
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

const props = defineProps({
  desligado: { type: Boolean, default: false },
});

const { t } = useI18n();
const linhas = computed(() => [
  {
    chave: 'dentro',
    icone: 'i-lucide-message-square',
    titulo: t('CANAL_24H.COMO_SAI.DENTRO_TITULO'),
    texto: t('CANAL_24H.COMO_SAI.DENTRO_TEXTO'),
  },
  {
    chave: 'fora',
    icone: 'i-lucide-smartphone',
    titulo: t('CANAL_24H.COMO_SAI.FORA_TITULO'),
    texto: props.desligado
      ? t('CANAL_24H.COMO_SAI.FORA_DESLIGADO')
      : t('CANAL_24H.COMO_SAI.FORA_TEXTO'),
    destaque: !props.desligado,
  },
  {
    chave: 'modelo',
    icone: 'i-lucide-file-check',
    titulo: t('CANAL_24H.COMO_SAI.MODELO_TITULO'),
    texto: t('CANAL_24H.COMO_SAI.MODELO_TEXTO'),
  },
]);
</script>

<template>
  <ul
    data-como-sai
    :aria-label="t('CANAL_24H.COMO_SAI.ROTULO')"
    class="m-0 overflow-hidden list-none divide-y rounded-xl ring-1 ring-inset ring-n-weak divide-n-weak"
  >
    <li
      v-for="linha in linhas"
      :key="linha.chave"
      :data-linha="linha.chave"
      class="flex items-start gap-3 px-4 py-3"
      :class="linha.destaque ? 'bg-n-blue-2' : ''"
    >
      <span
        class="grid shrink-0 rounded-lg size-8 place-items-center bg-n-solid-1 ring-1 ring-inset ring-n-weak text-n-slate-11"
        aria-hidden="true"
      >
        <span class="size-4" :class="linha.icone" />
      </span>
      <span class="flex flex-col min-w-0 gap-0.5">
        <span class="text-sm font-semibold text-n-slate-12">
          {{ linha.titulo }}
        </span>
        <span class="text-sm text-n-slate-11">{{ linha.texto }}</span>
      </span>
    </li>
  </ul>
</template>
