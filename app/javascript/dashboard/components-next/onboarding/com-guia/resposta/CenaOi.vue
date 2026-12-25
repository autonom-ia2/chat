<script setup>
import { ref, watch } from 'vue';
import { I18nT, useI18n } from 'vue-i18n';
import QRCode from 'qrcode';
import TituloDaCena from '../TituloDaCena.vue';
import EsperaDaCena from '../conectar/EsperaDaCena.vue';
import LinkDaCena from '../conectar/LinkDaCena.vue';

// No computador: o celular dela lê o código, e o WhatsApp abre com a mensagem
// escrita.
const props = defineProps({ link: { type: String, required: true } });
const emit = defineEmits(['semCelular']);

const { t } = useI18n();
const RAIZ = 'ONBOARDING_TRAIL.COM_GUIA.RESPOSTA.OI';
const texto = chave => t(`${RAIZ}.${chave}`);

const imagem = ref('');
watch(
  () => props.link,
  async link => {
    try {
      // Correção alta: o "oi" no meio cobre uma parte do desenho.
      imagem.value = await QRCode.toDataURL(link, {
        width: 512,
        margin: 0,
        errorCorrectionLevel: 'H',
      });
    } catch {
      emit('semCelular');
    }
  },
  { immediate: true }
);
</script>

<template>
  <div>
    <TituloDaCena>{{ texto('TITULO') }}</TituloDaCena>
    <div
      class="mt-8 grid grid-cols-[auto_1fr] items-center gap-8 rounded-2xl border border-n-weak bg-n-solid-1 p-6 shadow-sm dark:border-n-strong dark:bg-n-solid-2 md:baixa:mt-4 md:baixa:px-6 md:baixa:py-4"
    >
      <div
        class="relative grid size-[16.5rem] place-items-center rounded-2xl border border-n-weak bg-white p-4 md:baixa:size-60"
        data-qr
      >
        <img v-if="imagem" :src="imagem" :alt="texto('QR')" class="size-full" />
        <span
          v-if="imagem"
          class="absolute rounded-xl rounded-es-none border-4 border-solid border-white bg-[#008573] px-3 py-1 text-lg font-bold text-white"
          aria-hidden="true"
        >
          {{ texto('OI') }}
        </span>
      </div>
      <div class="min-w-0 text-n-slate-12">
        <I18nT
          :keypath="`${RAIZ}.PC_1`"
          tag="p"
          class="mb-0 text-lg"
          scope="global"
        >
          <template #seu>
            <b class="font-semibold">{{ texto('PC_1_SEU') }}</b>
          </template>
        </I18nT>
        <p class="mb-0 mt-2 text-lg">{{ texto('PC_2') }}</p>
        <EsperaDaCena class="mt-4" :texto="texto('ESPERA')" />
        <LinkDaCena
          class="mt-3"
          :rotulo="texto('SEM_CELULAR')"
          @click="emit('semCelular')"
        />
      </div>
    </div>
  </div>
</template>
