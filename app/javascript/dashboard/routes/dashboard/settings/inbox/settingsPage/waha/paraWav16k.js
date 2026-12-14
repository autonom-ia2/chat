// A música de espera vai para o motor em WAV PCM 16 bits, mono, 16 kHz (#3512, contrato seção 4). Quem converte é o
// navegador de quem envia: nem o motor nem o servidor precisam de ffmpeg.
export const TAXA = 16000;
export const MAXIMO_SEGUNDOS = 10 * 60;

// Erros que a tela mostra: o arquivo não toca como música, ou passa de 10 min.
export const NAO_TOCA = 'formato';
export const LONGA = 'longa';

const escrever = (vista, posicao, texto) => {
  [...texto].forEach((letra, i) =>
    vista.setUint8(posicao + i, letra.charCodeAt(0))
  );
};

// Amostras de -1 a 1 (um canal, 16 kHz) viram os bytes de um WAV PCM 16 bits.
export const bytesDoWav = amostras => {
  const bytes = amostras.length * 2;
  const vista = new DataView(new ArrayBuffer(44 + bytes));
  escrever(vista, 0, 'RIFF');
  vista.setUint32(4, 36 + bytes, true);
  escrever(vista, 8, 'WAVE');
  escrever(vista, 12, 'fmt ');
  vista.setUint32(16, 16, true);
  vista.setUint16(20, 1, true);
  vista.setUint16(22, 1, true);
  vista.setUint32(24, TAXA, true);
  vista.setUint32(28, TAXA * 2, true);
  vista.setUint16(32, 2, true);
  vista.setUint16(34, 16, true);
  escrever(vista, 36, 'data');
  vista.setUint32(40, bytes, true);
  amostras.forEach((amostra, i) => {
    const limitada = Math.max(-1, Math.min(1, amostra));
    vista.setInt16(
      44 + i * 2,
      limitada < 0 ? limitada * 0x8000 : limitada * 0x7fff,
      true
    );
  });
  return vista.buffer;
};

// MP3, WAV, OGG ou M4A → { wav, segundos }. Lança Error(NAO_TOCA) ou Error(LONGA).
export const paraWav16k = async arquivo => {
  const Contexto = window.AudioContext || window.webkitAudioContext;
  const contexto = new Contexto();
  let audio;
  try {
    audio = await contexto.decodeAudioData(await arquivo.arrayBuffer());
  } catch (_) {
    throw new Error(NAO_TOCA);
  } finally {
    contexto.close().catch(() => {});
  }
  if (!audio.duration) throw new Error(NAO_TOCA);
  if (audio.duration > MAXIMO_SEGUNDOS) throw new Error(LONGA);
  // O OfflineAudioContext de um canal mistura os canais e reamostra para 16 kHz.
  const offline = new OfflineAudioContext(
    1,
    Math.ceil(audio.duration * TAXA),
    TAXA
  );
  const fonte = offline.createBufferSource();
  fonte.buffer = audio;
  fonte.connect(offline.destination);
  fonte.start();
  const pronto = await offline.startRendering();
  return {
    wav: new Blob([bytesDoWav(pronto.getChannelData(0))], {
      type: 'audio/wav',
    }),
    segundos: Math.round(audio.duration),
  };
};
