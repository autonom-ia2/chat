<script setup>
import { computed } from 'vue';
import { I18nT, useI18n } from 'vue-i18n';
import { MICROFONE, useVozDoGuia } from './useVozDoGuia';
import GuideResposta from '../GuideResposta.vue';
import GuideUserMessage from '../GuideUserMessage.vue';
import { usePrimeiroNome } from './usePrimeiroNome';

// O microfone não foi liberado, ou a voz não abriu (#4086): a conversa segue por escrito, e o caminho para ligar está
// aqui. Os passos só aparecem quando o navegador não pergunta de novo, com os nomes que estão na tela do aparelho dela.
// `noMeio`: a conversa já começou, e um "Oi" agora pareceria recomeço.
const props = defineProps({ noMeio: { type: Boolean, default: false } });
const { t } = useI18n();
const { estado } = useVozDoGuia();
const nome = usePrimeiroNome();

const ehIphone =
  /* o iPad se apresenta como Mac; o toque entrega */
  navigator.userAgent.includes('iPhone') ||
  (navigator.userAgent.includes('Mac') && navigator.maxTouchPoints > 1);
const ehAndroid = navigator.userAgent.includes('Android');
const aparelho =
  (ehIphone && 'IPHONE') || (ehAndroid && 'ANDROID') || 'COMPUTADOR';
const icone = ehIphone
  ? 'i-lucide-text-align-start'
  : 'i-lucide-sliders-horizontal';
const mostraPassos = computed(() => estado.microfone === MICROFONE.PASSOS);
const recado = computed(() => {
  if (estado.microfone === MICROFONE.SEM_VOZ)
    return t('GUIA_VOZ.MICROFONE.SEM_VOZ');
  if (props.noMeio) return t('GUIA_VOZ.MICROFONE.DESLIGADO_NO_MEIO');
  return nome.value
    ? t('GUIA_VOZ.MICROFONE.DESLIGADO', { nome: nome.value })
    : t('GUIA_VOZ.MICROFONE.DESLIGADO_SEM_NOME');
});
</script>

<template>
  <div
    v-if="estado.microfone !== MICROFONE.LIVRE"
    data-microfone-desligado
    class="flex flex-col gap-4 w-full"
  >
    <GuideResposta :message="{ content: recado }" />
    <template v-if="mostraPassos">
      <GuideUserMessage
        :item="{ texto: $t('GUIA_VOZ.LIGAR_MICROFONE') }"
        destaque
      />
      <!-- O mesmo balão da resposta, com o desenho do botão dentro do texto. -->
      <div class="flex items-start gap-2 w-full">
        <span
          class="grid place-content-center size-7 mt-3 shrink-0 rounded-lg bg-n-blue-3 text-n-blue-11"
          aria-hidden="true"
        >
          <span class="i-lucide-sparkles size-4" />
        </span>
        <ol
          data-passos-do-microfone
          class="grid flex-1 min-w-0 gap-3 px-4 py-3 m-0 text-base leading-relaxed list-none border rounded-xl border-n-weak bg-n-solid-1 text-n-slate-12"
        >
          <li>
            <I18nT :keypath="`GUIA_VOZ.MICROFONE.${aparelho}.UM`" tag="span">
              <template #icone>
                <span
                  :class="icone"
                  class="inline-block mx-0.5 align-[-4px] size-5 text-n-blue-11"
                  aria-hidden="true"
                />
              </template>
            </I18nT>
          </li>
          <li>{{ $t(`GUIA_VOZ.MICROFONE.${aparelho}.DOIS`) }}</li>
          <li v-if="ehIphone">{{ $t('GUIA_VOZ.MICROFONE.IPHONE.TRES') }}</li>
          <li>{{ $t('GUIA_VOZ.MICROFONE.DEPOIS') }}</li>
        </ol>
      </div>
    </template>
  </div>
  <template v-else />
</template>
