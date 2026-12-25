<script setup>
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { AUDIO_FORMATS } from 'shared/constants/messages';
import AudioRecorder from 'dashboard/components/widgets/WootWriter/AudioRecorder.vue';
import GuideAPI from 'dashboard/api/autonomiaGuide';

// O Guia embaixo da cena: o que ele diz, o que está fazendo e o campo para
// falar ou escrever. O áudio vira texto na transcrição do Guia.
const props = defineProps({
  fala: { type: String, default: '' },
  // O que a pessoa acabou de dizer.
  dito: { type: String, default: '' },
  // O que ela mandou e não abriu: volta ao campo, para corrigir.
  noCampo: { type: String, default: '' },
  status: { type: String, default: '' },
  trabalhando: { type: Boolean, default: false },
  ocupado: { type: Boolean, default: false },
  podeSozinha: { type: Boolean, default: true },
  // A cena tem o próprio campo: dois na mesma tela confundem.
  semCampo: { type: Boolean, default: false },
  // Nenhuma cena da tela tem campo: no computador, o cartão fecha na fala.
  soFala: { type: Boolean, default: false },
});

const emit = defineEmits(['falar', 'mexeu', 'sozinha']);

const { t } = useI18n();
const texto = chave => t(`ONBOARDING_TRAIL.COM_GUIA.${chave}`);

const mensagem = ref('');
const campo = ref(null);
const gravador = ref(null);
// parada | pedindo | gravando | entendendo
const voz = ref('parada');
const semVoz = ref(false);

// Está com o campo na mão. Mandou, soltou.
const mexendo = ref(false);

const temTexto = computed(() => Boolean(mensagem.value.trim()));
// Ela ainda não mexeu no que voltou ao campo.
const comoVoltou = computed(
  () => Boolean(props.noCampo) && mensagem.value === props.noCampo
);
// Tocou nele: a seta aparece, para mandar de novo do jeito que está. Antes
// disso, o microfone continua à mão.
const tocado = ref(false);
const podeGravar =
  typeof window.MediaRecorder !== 'undefined' &&
  Boolean(navigator.mediaDevices?.getUserMedia);
const situacao = computed(() => {
  if (voz.value === 'gravando') return texto('OUVINDO');
  if (voz.value === 'entendendo') return texto('ENTENDENDO');
  return props.status;
});

// Escrever por cima troca tudo; a seta do teclado, ou o segundo toque, leva ao
// algarismo errado.
const selecionar = () =>
  campo.value?.setSelectionRange(0, mensagem.value.length, 'backward');

const focar = async () => {
  await nextTick();
  campo.value?.focus();
  if (comoVoltou.value) selecionar();
};

const tocou = () => {
  if (!comoVoltou.value || tocado.value) return;
  tocado.value = true;
  selecionar();
};

const dizer = conteudo => {
  semVoz.value = false;
  mexendo.value = false;
  mensagem.value = '';
  emit('falar', conteudo);
};

const enviar = () => {
  if (!temTexto.value || props.ocupado) return;
  const conteudo = mensagem.value.trim();
  voz.value = 'parada';
  dizer(conteudo);
};

// Sem microfone, com a permissão negada ou com a transcrição fora: ela escreve.
const seguirPorEscrito = () => {
  voz.value = 'parada';
  semVoz.value = true;
  focar();
};

const gravar = () => {
  emit('mexeu');
  semVoz.value = false;
  if (podeGravar) voz.value = 'pedindo';
  else seguirPorEscrito();
};

const comecou = () => {
  if (voz.value === 'pedindo') voz.value = 'gravando';
};

const gravacaoPronta = async ({ file }) => {
  if (voz.value !== 'entendendo') return;
  try {
    const { data } = await GuideAPI.transcrever(file);
    if (voz.value !== 'entendendo') return;
    if (!data.texto?.trim()) {
      seguirPorEscrito();
      return;
    }
    voz.value = 'parada';
    dizer(data.texto.trim());
  } catch {
    if (voz.value === 'entendendo') seguirPorEscrito();
  }
};

const terminarDeFalar = () => {
  if (voz.value !== 'gravando') return;
  voz.value = 'entendendo';
  gravador.value?.stopRecording();
};

const apagar = () => {
  voz.value = 'parada';
  focar();
};

watch(
  () => props.fala,
  () => {
    semVoz.value = false;
  }
);

watch(
  () => props.noCampo,
  async volta => {
    tocado.value = false;
    if (!volta || temTexto.value) return;
    mensagem.value = volta;
    await nextTick();
    // No celular, com o teclado ainda aberto.
    if (document.activeElement === campo.value) selecionar();
  }
);

const pegouOCampo = () => {
  mexendo.value = true;
  emit('mexeu');
};

const ocupada = () => mexendo.value || temTexto.value || voz.value !== 'parada';

defineExpose({ focar, ocupada });

const REDONDO =
  'grid size-12 shrink-0 place-items-center rounded-xl focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-brand disabled:opacity-50';
</script>

<template>
  <section
    :aria-label="texto('GUIA')"
    class="z-[3] w-full shrink-0 rounded-t-3xl border-t border-n-weak bg-n-solid-1 p-4 dark:border-n-strong dark:bg-n-solid-2 shadow-[0_-8px_32px_rgba(16,24,40,0.1)] md:mx-auto md:mb-8 md:w-[calc(100%-4rem)] md:max-w-[50rem] md:rounded-3xl md:border md:p-6 md:shadow-[0_16px_48px_rgba(16,24,40,0.12)] md:baixa:mb-4 md:baixa:max-w-[57.5rem] md:baixa:py-4"
    :class="{
      'md:baixa:grid md:baixa:grid-cols-[1fr_21.25rem] md:baixa:items-start md:baixa:gap-x-6':
        !soFala,
    }"
  >
    <header
      class="flex h-7 items-center gap-2 text-[0.9375rem] text-n-slate-11 md:baixa:col-span-2"
    >
      <span
        class="grid size-7 shrink-0 place-items-center rounded-lg bg-n-heroi text-white dark:bg-n-heroi-escuro"
      >
        <span class="i-lucide-sparkles size-4" aria-hidden="true" />
      </span>
      <b class="font-semibold text-n-slate-12">{{ texto('GUIA') }}</b>
      <template v-if="situacao">
        <span class="flex h-4 items-center gap-0.5" aria-hidden="true">
          <span
            v-for="barra in 3"
            :key="barra"
            class="h-2 w-[3px] rounded-sm bg-[#ff7a4d]"
            :class="{
              'motion-safe:animate-pulse': trabalhando || voz !== 'parada',
            }"
          />
        </span>
        <span class="min-w-0 truncate" role="status">{{ situacao }}</span>
      </template>
      <button
        v-if="podeSozinha"
        type="button"
        class="-my-2 ms-auto min-h-11 shrink-0 px-0 text-[0.9375rem] font-medium hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
        @click="emit('sozinha')"
      >
        {{ texto('FAZER_SOZINHO') }}
      </button>
    </header>

    <div
      role="log"
      class="mt-2 max-h-[11.5rem] min-h-[3.625rem] overflow-y-auto max-md:baixa:min-h-7 md:baixa:row-span-2 md:baixa:max-h-[7.25rem]"
      :class="{ 'md:min-h-0': soFala }"
    >
      <p
        v-if="dito"
        class="mb-1 text-base font-medium text-n-blue-11 [overflow-wrap:anywhere] motion-safe:animate-fade-in-up"
      >
        {{ dito }}
      </p>
      <p
        :key="semVoz ? 'sem-voz' : fala"
        class="mb-0 text-pretty text-lg text-n-slate-12 motion-safe:animate-fade-in-up md:text-xl"
      >
        {{ semVoz ? texto('SEM_MICROFONE') : fala }}
      </p>
    </div>

    <div
      class="relative mt-4 grid gap-4 md:baixa:mt-2"
      :class="{ 'md:hidden': semCampo && voz === 'parada' }"
    >
      <slot />
      <div
        v-if="voz !== 'parada'"
        class="flex h-12 items-center gap-3"
        :class="{ 'invisible absolute inset-x-0 bottom-0': voz === 'pedindo' }"
        data-gravacao
      >
        <button
          type="button"
          :aria-label="texto('APAGAR_GRAVACAO')"
          :class="REDONDO"
          class="text-n-slate-11 hover:bg-n-slate-3"
          @click="apagar"
        >
          <span class="i-lucide-trash-2 size-5" aria-hidden="true" />
        </button>
        <div class="h-11 min-w-0 flex-1 overflow-hidden" aria-hidden="true">
          <AudioRecorder
            ref="gravador"
            :audio-record-format="AUDIO_FORMATS.OGG"
            :wave-height="36"
            @recorder-progress-changed="comecou"
            @finish-record="gravacaoPronta"
            @mic-error="seguirPorEscrito"
            @record-error="seguirPorEscrito"
          />
        </div>
        <button
          type="button"
          :aria-label="texto('PARAR')"
          :disabled="voz !== 'gravando'"
          :class="REDONDO"
          class="bg-n-blue-11 text-white dark:bg-n-blue-9 dark:text-n-slate-1"
          @click="terminarDeFalar"
        >
          <span
            class="size-5"
            :class="
              voz === 'gravando'
                ? 'i-lucide-arrow-up'
                : 'i-lucide-loader-circle motion-safe:animate-spin'
            "
            aria-hidden="true"
          />
        </button>
      </div>
      <form
        v-if="!semCampo && (voz === 'parada' || voz === 'pedindo')"
        class="flex gap-3"
        @submit.prevent="enviar"
      >
        <input
          ref="campo"
          v-model="mensagem"
          type="text"
          autocomplete="off"
          :aria-label="texto('CAMPO')"
          :placeholder="texto('CAMPO')"
          class="reset-base !mb-0 h-12 min-w-0 flex-1 rounded-xl border border-solid border-n-slate-7 bg-n-solid-1 px-4 text-base text-n-slate-12 selection:bg-n-blue-6 selection:text-n-slate-12 placeholder:text-n-slate-11 focus:border-n-brand focus:outline-none focus:ring-1 focus:ring-n-brand"
          @click="tocou"
          @focus="pegouOCampo"
          @input="mexendo = true"
          @blur="mexendo = false"
        />
        <button
          v-if="temTexto && (!comoVoltou || tocado)"
          type="submit"
          :aria-label="texto('ENVIAR')"
          :disabled="ocupado"
          :class="REDONDO"
          class="bg-n-blue-11 text-white dark:bg-n-blue-9 dark:text-n-slate-1"
        >
          <span class="i-lucide-arrow-up size-5" aria-hidden="true" />
        </button>
        <button
          v-else
          type="button"
          :aria-label="texto('FALAR')"
          :disabled="ocupado || voz === 'pedindo'"
          :class="REDONDO"
          class="border border-solid border-n-slate-7 bg-n-solid-1 text-n-slate-12 hover:bg-n-slate-3"
          @click="gravar"
        >
          <span
            class="size-5"
            :class="
              voz === 'pedindo'
                ? 'i-lucide-loader-circle motion-safe:animate-spin'
                : 'i-lucide-mic'
            "
            aria-hidden="true"
          />
        </button>
      </form>
    </div>
  </section>
</template>
