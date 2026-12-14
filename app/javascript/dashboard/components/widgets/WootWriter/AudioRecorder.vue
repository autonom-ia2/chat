<script setup>
import getUuid from 'widget/helpers/uuid';
import { ref, onMounted, onUnmounted } from 'vue';
import WaveSurfer from 'wavesurfer.js';
import RecordPlugin from 'wavesurfer.js/dist/plugins/record.js';
import { format, intervalToDuration } from 'date-fns';
import { convertAudio } from './utils/audioConversionUtils';

const props = defineProps({
  audioRecordFormat: {
    type: String,
    required: true,
  },
  waveHeight: {
    type: Number,
    default: 100,
  },
});

const emit = defineEmits([
  'recorderProgressChanged',
  'finishRecord',
  'pause',
  'play',
  'recordError',
  'micError',
]);

const waveformContainer = ref(null);
const wavesurfer = ref(null);
const record = ref(null);
const isRecording = ref(false);
const isPlaying = ref(false);
const hasRecording = ref(false);
const recordedAudioUrl = ref(null);
let isUnmounted = false;
// #3367: quem recebe o áudio se a tela fechar depois do pedido de envio.
let entregarAoSair = null;
let preparando = false;

const formatTimeProgress = time => {
  const duration = intervalToDuration({ start: 0, end: time });
  return format(
    new Date(0, 0, 0, 0, duration.minutes, duration.seconds),
    'mm:ss'
  );
};

const AUDIO_EXTENSION_MAP = {
  'audio/ogg': 'ogg',
  'audio/mp3': 'mp3',
  'audio/mpeg': 'mp3',
  'audio/wav': 'wav',
  'audio/webm': 'webm',
};

const getRecordPluginOptions = audioFormat => {
  const options = {
    scrollingWaveform: true,
    renderRecordedAudio: false,
  };
  if (
    audioFormat === 'audio/ogg' &&
    MediaRecorder.isTypeSupported('audio/ogg;codecs=opus')
  ) {
    options.mimeType = 'audio/ogg;codecs=opus';
  }
  return options;
};

const initWaveSurfer = () => {
  wavesurfer.value = WaveSurfer.create({
    container: waveformContainer.value,
    waveColor: '#1F93FF',
    progressColor: '#6E6F73',
    height: props.waveHeight,
    barWidth: 2,
    barGap: 1,
    barRadius: 2,
    plugins: [
      RecordPlugin.create(getRecordPluginOptions(props.audioRecordFormat)),
    ],
  });

  wavesurfer.value.on('pause', () => emit('pause'));
  wavesurfer.value.on('play', () => emit('play'));

  record.value = wavesurfer.value.plugins[0];

  wavesurfer.value.on('finish', () => {
    isPlaying.value = false;
  });

  record.value.on('record-end', async blob => {
    // Unmounting stops the recorder too; that recording was discarded.
    if (isUnmounted && !entregarAoSair) return;
    preparando = true;
    try {
      const audioBlob = await convertAudio(blob, props.audioRecordFormat);
      // Use the converted blob's actual type, which may differ from the
      // requested format when the browser can't produce it (e.g. Safari falls
      // back to MP3 instead of OGG). This keeps the filename, content type, and
      // voice-note flag consistent with the real bytes.
      const audioType = audioBlob.type || props.audioRecordFormat;
      const ext = AUDIO_EXTENSION_MAP[audioType] || 'mp3';
      const fileName = `${getUuid()}.${ext}`;
      const file = new File([audioBlob], fileName, {
        type: audioType,
      });
      const recording = {
        name: file.name,
        type: file.type,
        size: file.size,
        file,
      };
      if (isUnmounted) {
        entregarAoSair?.(recording);
        return;
      }
      if (recordedAudioUrl.value) URL.revokeObjectURL(recordedAudioUrl.value);
      recordedAudioUrl.value = URL.createObjectURL(audioBlob);
      // Prévia do áudio gravado. Enviar logo depois de parar (a seta do #1702)
      // fecha o gravador e o destroy() cancela este carregamento: isso é
      // esperado e não é erro. Qualquer outra falha continua aparecendo.
      wavesurfer.value.load(recordedAudioUrl.value).catch(error => {
        if (isUnmounted) return;
        throw error;
      });
      emit('finishRecord', recording);
      hasRecording.value = true;
      isRecording.value = false;
    } catch (error) {
      if (isUnmounted) {
        entregarAoSair?.();
        return;
      }
      isRecording.value = false;
      hasRecording.value = false;
      emit('recordError', { error });
    }
  });

  record.value.on('record-progress', time => {
    emit('recorderProgressChanged', formatTimeProgress(time));
  });
};

// `aoSair` (#3367): recebe o áudio pronto, ou nada se ele não pôde ser preparado, quando a
// tela fecha antes de ele terminar. Só vale se há gravação para parar ou sendo preparada.
const stopRecording = aoSair => {
  if (isRecording.value) {
    const gravou =
      preparando || record.value.isRecording() || record.value.isPaused();
    if (aoSair && gravou) entregarAoSair = aoSair;
    record.value.stopRecording();
    isRecording.value = false;
  }
};

// startRecording asks for the microphone. A denied permission used to be an
// unhandled rejection; it now surfaces as micError (recordError stays reserved
// for a recording that could not be converted). If the recorder was
// unmounted while the browser was still asking, release the microphone.
const startRecording = async () => {
  isRecording.value = true;
  try {
    await record.value.startRecording();
    if (isUnmounted) {
      record.value.stopRecording();
      record.value.stopMic();
    }
  } catch (error) {
    isRecording.value = false;
    record.value?.stopMic();
    emit('micError', { error });
  }
};

const playPause = () => {
  if (hasRecording.value) {
    wavesurfer.value.playPause();
    isPlaying.value = !isPlaying.value;
  }
};

onMounted(() => {
  initWaveSurfer();
  startRecording();
});

onUnmounted(() => {
  isUnmounted = true;
  if (recordedAudioUrl.value) {
    URL.revokeObjectURL(recordedAudioUrl.value);
    recordedAudioUrl.value = null;
  }
  if (wavesurfer.value) {
    wavesurfer.value.destroy();
  }
});

defineExpose({ playPause, stopRecording, record });
</script>

<template>
  <div ref="waveformContainer" class="w-full p-1" />
</template>
