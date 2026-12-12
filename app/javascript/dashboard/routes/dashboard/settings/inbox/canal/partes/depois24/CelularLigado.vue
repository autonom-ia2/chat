<script setup>
// #3669 (tela 21, régua de 11/12) — a frente da parte: o estado numa frase e a chave que liga e desliga a resposta pelo
// celular. Desligar não desconecta: o celular continua em Aparelhos conectados e volta sem QR Code. Os ajustes abrem
// dentro deste cartão (slot rodape).
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import FrenteDaParte from './FrenteDaParte.vue';

const props = defineProps({
  ligado: { type: Boolean, default: false },
  numero: { type: String, default: '' },
  enviadas: { type: Number, default: 0 },
  mudando: { type: Boolean, default: false },
  naoMudou: { type: Boolean, default: false },
  // Pausado (o "Só pausar" do desconectar) não é o mesmo que a chave desligada: nada sai e as ligações param.
  pausado: { type: Boolean, default: false },
  comLigacoes: { type: Boolean, default: false },
});
const emit = defineEmits(['update:ligado']);

const { t } = useI18n();
const texto = computed(() => {
  if (props.mudando) return t('CANAL_24H.LIGADO.MUDANDO');
  if (props.pausado) {
    return props.comLigacoes
      ? t('CANAL_24H.FRENTE.PAUSADO_TEXTO_COM_LIGACOES')
      : t('CANAL_24H.FRENTE.PAUSADO_TEXTO');
  }
  if (!props.ligado) return t('CANAL_24H.LIGADO.DESLIGADO_TEXTO');
  return props.numero
    ? t(
        'CANAL_24H.FRENTE.LIGADO_TEXTO',
        { numero: props.numero, n: props.enviadas },
        props.enviadas
      )
    : t(
        'CANAL_24H.FRENTE.LIGADO_TEXTO_SEM_NUMERO',
        { n: props.enviadas },
        props.enviadas
      );
});
</script>

<template>
  <FrenteDaParte
    id="d24-ligado"
    data-celular-ligado
    marca="chave-24h"
    icone="i-lucide-smartphone"
    :titulo="
      ligado
        ? t('CANAL_24H.FRENTE.LIGADO_TITULO')
        : pausado
          ? t('CANAL_24H.FRENTE.PAUSADO_TITULO')
          : t('CANAL_24H.FRENTE.DESLIGADO_TITULO')
    "
    :texto="texto"
    :rotulo="t('CANAL_24H.LIGADO.TITULO')"
    :ligada="ligado"
    :travada="mudando"
    @update:ligada="valor => emit('update:ligado', valor)"
  >
    <slot name="estado" />
    <p
      v-if="naoMudou"
      data-nao-mudou
      role="alert"
      class="flex items-start gap-2 px-4 py-3 m-0 text-sm rounded-xl bg-n-ruby-2 ring-1 ring-inset ring-n-ruby-6 text-n-slate-12"
    >
      <span
        class="i-lucide-circle-alert size-4 mt-0.5 shrink-0 text-n-ruby-11"
        aria-hidden="true"
      />
      {{ t('CANAL_24H.LIGADO.NAO_MUDOU') }}
    </p>
    <template v-if="$slots.default" #rodape>
      <slot />
    </template>
  </FrenteDaParte>
</template>
