// O áudio da ligação da caixa WAHA (#3502, protocolo c2y-calls-1 do motor): PCM s16le 16 kHz mono nos dois
// sentidos por WebSocket, direto entre o navegador e o motor, com a senha curta que o painel assina.
// Um só por aba (uma ligação por atendente). O microfone abre ANTES de atender no motor: se o navegador negar, a
// ligação segue tocando no celular.
const TAXA = 16000;
// 60 ms a 16 kHz: o tamanho do quadro do motor.
const AMOSTRAS_POR_QUADRO = 960;
// Folga antes de tocar o que chega, para a rede não picotar a voz.
const FOLGA_S = 0.08;

// Reduz o microfone para 16 kHz e manda quadros de 60 ms em s16le. Escrito aqui, como texto, para não depender de
// configuração do empacotador (o AudioWorklet precisa de um arquivo próprio).
const CODIGO_DA_CAPTURA = `
class Captura extends AudioWorkletProcessor {
  constructor(options) {
    super();
    this.passo = sampleRate / ${TAXA};
    this.posicao = 0;
    this.quadro = new Int16Array(${AMOSTRAS_POR_QUADRO});
    this.preenchido = 0;
  }
  process(inputs) {
    const canal = inputs[0] && inputs[0][0];
    if (!canal) return true;
    while (this.posicao < canal.length) {
      const i = Math.floor(this.posicao);
      const fracao = this.posicao - i;
      const a = canal[i];
      const b = i + 1 < canal.length ? canal[i + 1] : a;
      const amostra = Math.max(-1, Math.min(1, a + (b - a) * fracao));
      this.quadro[this.preenchido++] = amostra < 0 ? amostra * 0x8000 : amostra * 0x7fff;
      if (this.preenchido === this.quadro.length) {
        this.port.postMessage(this.quadro.buffer.slice(0));
        this.preenchido = 0;
      }
      this.posicao += this.passo;
    }
    this.posicao -= canal.length;
    return true;
  }
}
registerProcessor('captura-c2y', Captura);
`;

export const ERRO_DO_MICROFONE = Object.freeze({
  BLOQUEADO: 'bloqueado',
  SEM_MICROFONE: 'sem_microfone',
  OCUPADO: 'ocupado',
});

// O motivo em linguagem de tela para o erro do getUserMedia.
export const motivoDoErroDoMicrofone = erro => {
  const nome = erro?.name;
  if (nome === 'NotAllowedError' || nome === 'SecurityError')
    return ERRO_DO_MICROFONE.BLOQUEADO;
  if (nome === 'NotFoundError' || nome === 'OverconstrainedError')
    return ERRO_DO_MICROFONE.SEM_MICROFONE;
  return ERRO_DO_MICROFONE.OCUPADO;
};

// Converte s16le em Float32 para tocar.
export const paraFloat = buffer => {
  const pcm = new Int16Array(buffer);
  const saida = new Float32Array(pcm.length);
  for (let i = 0; i < pcm.length; i += 1) saida[i] = pcm[i] / 0x8000;
  return saida;
};

const sessao = {
  contexto: null,
  microfone: null,
  fonte: null,
  captura: null,
  socket: null,
  proximo: 0,
  silenciado: false,
  aoTrocarMicrofone: null,
};

const RESTRICOES = {
  audio: {
    echoCancellation: true,
    noiseSuppression: true,
    autoGainControl: true,
  },
};

const ligarFonte = () => {
  sessao.fonte?.disconnect();
  sessao.fonte = sessao.contexto.createMediaStreamSource(sessao.microfone);
  sessao.fonte.connect(sessao.captura);
  sessao.microfone.getAudioTracks().forEach(trilha => {
    trilha.enabled = !sessao.silenciado;
    // O fone saiu: volta para o microfone padrão do computador, sem derrubar a ligação.
    trilha.onended = async () => {
      try {
        sessao.microfone =
          await navigator.mediaDevices.getUserMedia(RESTRICOES);
        ligarFonte();
        sessao.aoTrocarMicrofone?.();
      } catch (_) {
        /* sem outro microfone: o cliente para de ouvir, e o botão de silenciar continua */
      }
    };
  });
};

// Pede o microfone (o navegador pergunta na primeira vez). Lança o erro do getUserMedia.
export const abrirMicrofone = async () => {
  if (sessao.microfone) return;
  sessao.microfone = await navigator.mediaDevices.getUserMedia(RESTRICOES);
};

const prepararAudio = async () => {
  if (sessao.contexto) return;
  sessao.contexto = new AudioContext();
  const url = URL.createObjectURL(
    new Blob([CODIGO_DA_CAPTURA], { type: 'application/javascript' })
  );
  await sessao.contexto.audioWorklet.addModule(url);
  URL.revokeObjectURL(url);
  sessao.captura = new AudioWorkletNode(sessao.contexto, 'captura-c2y');
  // Ligado ao destino por um volume zero: sem isso o navegador pode não processar a captura (e nada se ouve aqui).
  const mudo = sessao.contexto.createGain();
  mudo.gain.value = 0;
  sessao.captura.connect(mudo).connect(sessao.contexto.destination);
  sessao.captura.port.onmessage = ({ data }) => {
    if (sessao.socket?.readyState === WebSocket.OPEN) sessao.socket.send(data);
  };
  ligarFonte();
  sessao.proximo = 0;
};

const tocar = buffer => {
  const { contexto } = sessao;
  const amostras = paraFloat(buffer);
  if (!amostras.length) return;
  const audio = contexto.createBuffer(1, amostras.length, TAXA);
  audio.copyToChannel(amostras, 0);
  const no = contexto.createBufferSource();
  no.buffer = audio;
  no.connect(contexto.destination);
  const agora = contexto.currentTime;
  if (sessao.proximo < agora) sessao.proximo = agora + FOLGA_S;
  no.start(sessao.proximo);
  sessao.proximo += audio.duration;
};

const retomarAudio = () => sessao.contexto?.resume().catch(() => {});

// Abre o áudio da ligação e só resolve quando o socket abriu (se fechar antes, rejeita com o código). aoStatus
// recebe o status do motor ({ status, reason }); aoFechar, o código e o motivo de fechamento depois de aberto (1000 = a ligação
// terminou; os outros, ver o motor).
export const conectar = async (
  url,
  { aoStatus, aoFechar, aoTrocarMicrofone }
) => {
  await prepararAudio();
  sessao.aoTrocarMicrofone = aoTrocarMicrofone;
  // Depois de recarregar a página, o navegador só libera o som com um toque na tela: retoma no primeiro.
  if (sessao.contexto.state === 'suspended') {
    sessao.contexto.resume().catch(() => {});
    document.addEventListener('pointerdown', retomarAudio, { once: true });
  }
  sessao.socket?.close();
  const socket = new WebSocket(url);
  socket.binaryType = 'arraybuffer';
  socket.onmessage = ({ data }) => {
    if (typeof data === 'string') {
      try {
        const mensagem = JSON.parse(data);
        if (mensagem.type === 'status') aoStatus?.(mensagem.call || {});
      } catch (_) {
        /* status fora do formato: ignora */
      }
      return;
    }
    tocar(data);
  };
  sessao.socket = socket;
  await new Promise((abriu, naoAbriu) => {
    socket.onopen = () => abriu();
    socket.onclose = ({ code }) => {
      if (sessao.socket === socket) sessao.socket = null;
      naoAbriu(Object.assign(new Error('audio socket closed'), { code }));
    };
  });
  socket.onclose = ({ code, reason }) => {
    if (sessao.socket === socket) sessao.socket = null;
    aoFechar?.(code, reason);
  };
};

export const silenciar = silenciado => {
  sessao.silenciado = silenciado;
  sessao.microfone?.getAudioTracks().forEach(trilha => {
    trilha.enabled = !silenciado;
  });
};

// Fecha tudo: socket, microfone (a luz do microfone apaga) e o áudio.
export const fecharAudio = () => {
  const { socket } = sessao;
  sessao.socket = null;
  if (socket) {
    socket.onclose = null;
    socket.close(1000);
  }
  sessao.microfone?.getTracks().forEach(trilha => {
    trilha.onended = null;
    trilha.stop();
  });
  sessao.fonte?.disconnect();
  sessao.captura?.disconnect();
  sessao.contexto?.close().catch(() => {});
  Object.assign(sessao, {
    contexto: null,
    microfone: null,
    fonte: null,
    captura: null,
    proximo: 0,
    silenciado: false,
    aoTrocarMicrofone: null,
  });
};
