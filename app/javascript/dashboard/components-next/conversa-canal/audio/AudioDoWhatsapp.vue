<script setup>
// Áudio no balão com a cara do WhatsApp (#1702): play, a onda do próprio áudio
// (cinza, pintando de verde conforme toca, com a bolinha), o tempo embaixo e a
// foto de quem mandou com o microfone; tocando, a foto vira a velocidade.
// A onda só é calculada quando o balão aparece na tela. Baixar fica no menu da
// mensagem, como no app. Sem a pele, o balão usa o player de sempre.
import {
  computed,
  getCurrentInstance,
  onBeforeUnmount,
  ref,
  useTemplateRef,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { useIntersectionObserver } from '@vueuse/core';
import Icon from 'next/icon/Icon.vue';
import Avatar from 'next/avatar/Avatar.vue';
import { timeStampAppendedURL } from 'dashboard/helper/URLHelper';
import { useEmitter } from 'dashboard/composables/emitter';
import { emitter } from 'shared/helpers/mitt';
import { useMessageContext } from '../../message/provider.js';
import { MESSAGE_STATUS } from '../../message/constants';
import { BARRAS, carregarOnda, tempoDoAudio } from './ondaDoAudio';
import { audioArquivo, audioDeVoz, audioOuvido } from '../marcasDaMensagem';
import { useRostoDoEco } from '../useRostoDoEco';

const props = defineProps({
  attachment: { type: Object, required: true },
  // #3530: a gravação de uma ligação mostra quem atendeu ({ name, src }) com o telefone, no lugar do círculo laranja
  // do arquivo de áudio. null nos outros áudios.
  rostoDaLigacao: { type: Object, default: null },
});

const { t } = useI18n();
const { sender, orientation, contentAttributes, status, inboxId } =
  useMessageContext();
// Ainda subindo (status `progress`): no lugar do play, o anel girando com o relógio,
// como o app mostra o áudio que está sendo enviado. O relógio da hora vem da meta.
const enviando = computed(() => status?.value === MESSAGE_STATUS.PROGRESS);
// Enviada (direita): a foto fica à esquerda, como no app; recebida: à direita.
const enviada = computed(() => orientation?.value === 'right');
const { uid } = getCurrentInstance();
// Enviada que o cliente já ouviu (played_at): o microfone fica azul, como no app.
const ouvidoPeloCliente = computed(
  () => enviada.value && audioOuvido(contentAttributes?.value)
);

// Áudio de voz (PTT, #1709): `meta.is_voice_message`. Sem a marca, o balão segue o
// mesmo desenho de voz (a Cloud e o painel antigo não marcam); a marca fica registrada
// no balão para o desenho de "arquivo de áudio" quando vier o sinal do contrário.
const deVoz = computed(() => audioDeVoz(props.attachment));
// Arquivo de áudio: no app, círculo laranja com fone de ouvido no lugar da foto.
const deArquivo = computed(() => audioArquivo(props.attachment));

// Uma altura por nível, de 5 a 22 px, como no app: o silêncio vira barra baixa, não
// ponto (print do WhatsApp do Rodrigo, 16/10).
const ALTURAS = [
  'h-[5px]',
  'h-[6px]',
  'h-[8px]',
  'h-[9px]',
  'h-[11px]',
  'h-[12px]',
  'h-[14px]',
  'h-[15px]',
  'h-[17px]',
  'h-[18px]',
  'h-[20px]',
  'h-[22px]',
];
// Enquanto a onda não chega (ou se o arquivo não puder ser lido): barras neutras.
const NEUTRAS = Array.from(
  { length: BARRAS },
  (_, i) => [2, 4, 6, 3, 5, 2, 3][i % 7]
);
const VELOCIDADES = [1, 1.5, 2];
const PULO = 5;

const raiz = useTemplateRef('raiz');
const player = useTemplateRef('player');
const trilha = useTemplateRef('trilha');

const barras = ref(null);
const duracao = ref(0);
const atual = ref(0);
const tocando = ref(false);
const ouvido = ref(false);
const velocidade = ref(1);
const arrastando = ref(false);

const endereco = computed(() => timeStampAppendedURL(props.attachment.dataUrl));

// A onda: uma vez, quando o balão aparece na tela.
const cancelar = new AbortController();
let pediuOnda = false;
const pedirOnda = async () => {
  if (pediuOnda) return;
  pediuOnda = true;
  const onda = await carregarOnda(endereco.value, { signal: cancelar.signal });
  if (!onda) return;
  barras.value = onda.barras;
  if (!duracao.value) duracao.value = onda.duracao;
};
const { stop: pararDeObservar } = useIntersectionObserver(
  raiz,
  ([entrada]) => {
    if (!entrada?.isIntersecting) return;
    pararDeObservar();
    pedirOnda();
  },
  { rootMargin: '200px' }
);
onBeforeUnmount(() => cancelar.abort());

const niveis = computed(() => barras.value || NEUTRAS);
const progresso = computed(() =>
  duracao.value ? Math.min(1, atual.value / duracao.value) : 0
);
const barraAtual = computed(() =>
  Math.min(BARRAS - 1, Math.floor(progresso.value * BARRAS))
);
const mostrarVelocidade = computed(() => tocando.value || atual.value > 0);
const tempo = computed(() =>
  tempoDoAudio(mostrarVelocidade.value ? atual.value : duracao.value)
);

// Arquivo gravado no navegador (WebM/Opus) chega sem duração: pular para o fim
// faz o navegador calcular, e volta ao começo.
const descobrirDuracao = () => {
  const el = player.value;
  if (!el) return;
  if (Number.isFinite(el.duration)) {
    duracao.value = el.duration;
    return;
  }
  const aoAndar = () => {
    el.removeEventListener('timeupdate', aoAndar);
    el.currentTime = 0;
    if (Number.isFinite(el.duration)) duracao.value = el.duration;
  };
  el.addEventListener('timeupdate', aoAndar);
  el.currentTime = Number.MAX_SAFE_INTEGER;
};

useEmitter('pause_playing_audio', quem => {
  if (quem !== uid && tocando.value) player.value?.pause();
});

const tocarOuPausar = async () => {
  const el = player.value;
  if (!el) return;
  pedirOnda();
  if (!el.paused) {
    el.pause();
    return;
  }
  emitter.emit('pause_playing_audio', uid);
  el.playbackRate = velocidade.value;
  await el.play();
};

const irPara = segundos => {
  const el = player.value;
  if (!el || !duracao.value) return;
  const destino = Math.max(0, Math.min(duracao.value, segundos));
  el.currentTime = destino;
  atual.value = destino;
};

// #3508: o toque no tempo de uma fala da ligação gravada toca dali.
const ouvirDe = async segundos => {
  const el = player.value;
  if (!el) return;
  el.currentTime = Math.max(0, segundos);
  atual.value = el.currentTime;
  if (el.paused) await tocarOuPausar();
};
defineExpose({ ouvirDe });

const irParaOPonteiro = evento => {
  const caixa = trilha.value?.getBoundingClientRect();
  if (!caixa?.width) return;
  irPara(((evento.clientX - caixa.left) / caixa.width) * duracao.value);
};

const comecarArraste = evento => {
  arrastando.value = true;
  trilha.value?.setPointerCapture?.(evento.pointerId);
  irParaOPonteiro(evento);
};
const arrastar = evento => {
  if (arrastando.value) irParaOPonteiro(evento);
};
const soltar = () => {
  arrastando.value = false;
};

const aoTeclar = evento => {
  const MOVER = { ArrowRight: PULO, ArrowLeft: -PULO };
  if (!(evento.key in MOVER)) return;
  evento.preventDefault();
  irPara(atual.value + MOVER[evento.key]);
};

const trocarVelocidade = () => {
  const proxima =
    VELOCIDADES[
      (VELOCIDADES.indexOf(velocidade.value) + 1) % VELOCIDADES.length
    ];
  velocidade.value = proxima;
  if (player.value) player.value.playbackRate = proxima;
};

const aoTocar = () => {
  tocando.value = true;
  ouvido.value = true;
};

const aoTerminar = () => {
  atual.value = 0;
  velocidade.value = 1;
  if (player.value) player.value.playbackRate = 1;
};

// Mandado pelo celular numa caixa WAHA: nunca a foto do remetente (#1941).
const rostoDoEco = useRostoDoEco(contentAttributes, inboxId);
const rosto = computed(
  () =>
    rostoDoEco.value || {
      name: sender.value?.name || '',
      src: sender.value?.thumbnail || sender.value?.avatar_url || '',
    }
);
</script>

<template>
  <div
    ref="raiz"
    class="flex flex-col w-full"
    :class="enviada ? '' : 'pb-3'"
    data-audio-do-whatsapp
    :data-audio-de-voz="deVoz ? '' : undefined"
  >
    <audio
      ref="player"
      class="hidden"
      preload="metadata"
      playsinline
      :src="endereco"
      @loadedmetadata="descobrirDuracao"
      @timeupdate="atual = player?.currentTime || 0"
      @play="aoTocar"
      @pause="tocando = false"
      @ended="aoTerminar"
    />
    <div
      class="flex items-center gap-2.5 w-full min-w-0"
      :class="enviada ? 'flex-row-reverse' : ''"
    >
      <div
        class="flex items-center flex-1 min-w-0 gap-1.5"
        :class="enviada ? 'pe-1' : 'ps-1'"
      >
        <span
          v-if="enviando"
          role="status"
          class="relative grid place-content-center size-11 flex-shrink-0 text-[#3B3B3B] dark:text-[#FAFAFA]"
          :aria-label="t('CONVERSA_CANAL.AUDIO.ENVIANDO')"
          data-audio-enviando
        >
          <span
            class="absolute inset-1.5 rounded-full border-2 border-current border-t-transparent opacity-60 animate-spin"
            aria-hidden="true"
          />
          <Icon icon="i-ph-clock" class="size-4" aria-hidden="true" />
        </span>
        <button
          v-else
          type="button"
          class="grid place-content-center size-11 flex-shrink-0 rounded-full text-[#3B3B3B] dark:text-[#FAFAFA] focus-visible:outline focus-visible:outline-2 focus-visible:outline-[#53BDEB]"
          :aria-label="
            tocando
              ? t('CONVERSA_CANAL.AUDIO.PAUSAR')
              : t('CONVERSA_CANAL.AUDIO.TOCAR')
          "
          data-tocar-audio
          @click="tocarOuPausar"
        >
          <Icon
            :icon="tocando ? 'i-ph-pause-fill' : 'i-ph-play-fill'"
            class="size-5"
          />
        </button>

        <div class="flex flex-col flex-1 min-w-0 pt-4">
          <div
            ref="trilha"
            role="slider"
            tabindex="0"
            :aria-label="t('CONVERSA_CANAL.AUDIO.ONDA')"
            :aria-valuemin="0"
            :aria-valuemax="Math.round(duracao)"
            :aria-valuenow="Math.round(atual)"
            :aria-valuetext="tempo"
            class="relative flex items-center justify-between h-[26px] cursor-pointer touch-none select-none outline-none focus-visible:ring-2 focus-visible:ring-[#53BDEB] rounded"
            data-onda-do-audio
            @pointerdown="comecarArraste"
            @pointermove="arrastar"
            @pointerup="soltar"
            @pointercancel="soltar"
            @keydown="aoTeclar"
          >
            <span
              v-for="(nivel, indice) in niveis"
              :key="indice"
              class="relative flex items-center justify-center w-[3px] flex-shrink-0 h-full"
            >
              <span
                class="w-[3px] rounded-full"
                :class="[
                  ALTURAS[nivel],
                  indice <= barraAtual && (tocando || atual > 0)
                    ? 'bg-[#0A0A0A]/60 dark:bg-white/75'
                    : 'bg-[#0A0A0A]/25 dark:bg-white/40',
                ]"
              />
              <span
                v-if="indice === barraAtual"
                class="absolute size-[13px] rounded-full bg-[#53BDEB]"
                :class="{ 'scale-125': arrastando }"
                aria-hidden="true"
              />
            </span>
          </div>
          <span
            class="mt-1 text-[11px] leading-4 tabular-nums text-[#666666] dark:text-[#A7A8A8]"
            data-tempo-do-audio
          >
            {{ tempo }}
          </span>
        </div>
      </div>

      <button
        v-if="mostrarVelocidade"
        type="button"
        class="grid place-content-center h-[26px] w-[52px] flex-shrink-0 rounded-full bg-[#0A0A0A]/[0.08] dark:bg-[#000]/30 text-[13px] font-semibold tabular-nums text-[#0A0A0A] dark:text-[#FAFAFA]"
        :aria-label="t('CONVERSA_CANAL.AUDIO.VELOCIDADE')"
        data-velocidade-do-audio
        @click="trocarVelocidade"
      >
        {{ `${velocidade.toFixed(1)}×`.replace('.', ',') }}
      </button>
      <!-- #3508: o círculo do arquivo de áudio também toca e pausa (o alvo maior ao toque). O play ao lado
           continua sendo o controle do teclado e do leitor de tela. -->
      <span
        v-else-if="rostoDaLigacao"
        class="relative flex-shrink-0"
        aria-hidden="true"
        data-rosto-da-ligacao
      >
        <Avatar v-bind="rostoDaLigacao" :size="52" rounded-full />
        <span
          class="absolute bottom-0 grid place-content-center size-[22px] rounded-full bg-white dark:bg-[#242626] text-[#008069] dark:text-[#21C063] ltr:left-0 rtl:right-0"
        >
          <Icon icon="i-ph-phone-fill" class="size-[14px]" />
        </span>
      </span>
      <button
        v-else-if="deArquivo"
        type="button"
        tabindex="-1"
        class="grid place-content-center size-[52px] flex-shrink-0 rounded-full bg-[#FF9500] text-white"
        aria-hidden="true"
        data-audio-arquivo
        @click="tocarOuPausar"
      >
        <Icon icon="i-ph-headphones-fill" class="size-7" />
      </button>
      <span v-else class="relative flex-shrink-0" aria-hidden="true">
        <Avatar v-bind="rosto" :size="52" rounded-full />
        <span
          class="absolute bottom-0 grid place-content-center"
          :class="[
            enviada ? 'ltr:right-0 rtl:left-0' : 'ltr:left-0 rtl:right-0',
            ouvidoPeloCliente
              ? 'text-[#53BDEB]'
              : enviada
                ? 'text-[#0A0A0A]/45 dark:text-white/50'
                : ouvido
                  ? 'text-[#53BDEB]'
                  : 'text-[#21C063]',
          ]"
        >
          <Icon icon="i-ph-microphone-fill" class="size-[22px]" />
        </span>
      </span>
      <span v-if="ouvidoPeloCliente" class="sr-only" data-audio-ouvido>
        {{ t('CONVERSA_CANAL.AUDIO_OUVIDO') }}
      </span>
    </div>
    <p
      v-if="attachment.transcribedText"
      class="mt-1 px-2 pb-1 text-[13px] leading-5 break-words text-[#3B4A54] dark:text-[#FAFAFA]"
      data-transcricao-do-audio
    >
      {{ attachment.transcribedText }}
    </p>
  </div>
</template>
