// O som de quem ouve uma ligação ao vivo (#3890, papel "listen" do c2y-calls-1): o motor (ou a porta oficial) manda PCM
// s16le 16 kHz ESTÉREO intercalado, o cliente à esquerda e quem atende à direita, em quadros de 60 ms. Só recebe: o
// microfone nunca é pedido e nada sai deste navegador. Um por aba.
import { paraFloat } from 'dashboard/composables/audioDaLigacaoWaha';

const TAXA = 16000;
// Folga antes de tocar o que chega, para a rede não picotar a voz.
const FOLGA_S = 0.12;
// Atrasou mais que isto (a aba ficou em segundo plano): pula para o agora, em vez de acumular atraso.
const ATRASO_MAXIMO_S = 1;

// Separa o estéreo intercalado nos dois lados, e o nível (0 a 1) de cada um, para os medidores.
export const separarLados = buffer => {
  const amostras = paraFloat(buffer);
  const metade = Math.floor(amostras.length / 2);
  const cliente = new Float32Array(metade);
  const atendente = new Float32Array(metade);
  let somaCliente = 0;
  let somaAtendente = 0;
  for (let i = 0; i < metade; i += 1) {
    cliente[i] = amostras[2 * i];
    atendente[i] = amostras[2 * i + 1];
    somaCliente += cliente[i] * cliente[i];
    somaAtendente += atendente[i] * atendente[i];
  }
  const nivel = soma =>
    metade ? Math.min(1, Math.sqrt(soma / metade) * 4) : 0;
  return {
    cliente,
    atendente,
    niveis: { cliente: nivel(somaCliente), atendente: nivel(somaAtendente) },
  };
};

const sessao = {
  contexto: null,
  volume: null,
  socket: null,
  proximo: 0,
  aoPausar: null,
  // o socket que ainda está abrindo: quem o trocar ou parar avisa quem esperava por ele
  desistir: null,
};

const desistirDoQueAbria = () => {
  sessao.desistir?.();
  sessao.desistir = null;
};

// O navegador do celular só deixa o som tocar se ele nasce no toque da pessoa: chamar antes de qualquer espera.
export const prepararSom = () => {
  if (!sessao.contexto) {
    sessao.contexto = new AudioContext();
    sessao.volume = sessao.contexto.createGain();
    sessao.volume.connect(sessao.contexto.destination);
    sessao.proximo = 0;
    // Celular bloqueado, outra mídia tocando, aba em segundo plano: o som pausa e a tela precisa dizer.
    sessao.contexto.onstatechange = () => {
      sessao.aoPausar?.(sessao.contexto?.state !== 'running');
    };
  }
  sessao.contexto.resume().catch(() => {});
};

// "Ouvir de novo" do aviso "O som pausou": também no toque da pessoa.
export const retomarSom = () => sessao.contexto?.resume().catch(() => {});

export const somPausado = () =>
  Boolean(sessao.contexto) && sessao.contexto.state !== 'running';

const tocar = lados => {
  const { contexto } = sessao;
  if (!lados.cliente.length) return;
  const audio = contexto.createBuffer(2, lados.cliente.length, TAXA);
  audio.copyToChannel(lados.cliente, 0);
  audio.copyToChannel(lados.atendente, 1);
  const no = contexto.createBufferSource();
  no.buffer = audio;
  no.connect(sessao.volume);
  const agora = contexto.currentTime;
  if (sessao.proximo < agora || sessao.proximo > agora + ATRASO_MAXIMO_S)
    sessao.proximo = agora + FOLGA_S;
  no.start(sessao.proximo);
  sessao.proximo += audio.duration;
};

// Abre o som e só resolve quando o socket abriu (se fechar antes, rejeita com o código). aoStatus recebe o status da
// ligação ({ status, onHold, listeners… }); aoNivel, os níveis de cada lado a cada quadro; aoFechar, o código depois de
// aberto (1000 = a ligação terminou; 4409 = a mesma pessoa abriu o som em outra janela); aoPausar, true quando o
// navegador pausou o som e false quando ele voltou.
export const ouvir = async (
  url,
  { aoStatus, aoNivel, aoFechar, aoPausar } = {}
) => {
  prepararSom();
  sessao.aoPausar = aoPausar || null;
  desistirDoQueAbria();
  if (sessao.socket) {
    sessao.socket.onclose = null;
    sessao.socket.close(1000);
  }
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
    const lados = separarLados(data);
    // pausado, o relógio do som para: o que chegasse ficaria na fila e tocaria atrasado na volta
    if (!somPausado()) tocar(lados);
    // Som pausado: as barras param, para a tela não dizer que está tocando.
    aoNivel?.(somPausado() ? { cliente: 0, atendente: 0 } : lados.niveis);
  };
  sessao.socket = socket;
  await new Promise((abriu, naoAbriu) => {
    sessao.desistir = () =>
      naoAbriu(
        Object.assign(new Error('listen socket replaced'), {
          substituido: true,
        })
      );
    socket.onopen = () => {
      sessao.desistir = null;
      abriu();
    };
    socket.onclose = ({ code }) => {
      sessao.desistir = null;
      if (sessao.socket === socket) sessao.socket = null;
      naoAbriu(Object.assign(new Error('listen socket closed'), { code }));
    };
  });
  socket.onclose = ({ code }) => {
    if (sessao.socket === socket) sessao.socket = null;
    aoFechar?.(code);
  };
};

// 0 a 1.
export const mudarVolume = valor => {
  if (sessao.volume) sessao.volume.gain.value = valor;
};

export const pararDeOuvir = () => {
  desistirDoQueAbria();
  const { socket } = sessao;
  sessao.socket = null;
  if (socket) {
    socket.onclose = null;
    socket.close(1000);
  }
  sessao.volume?.disconnect();
  if (sessao.contexto) sessao.contexto.onstatechange = null;
  sessao.contexto?.close().catch(() => {});
  Object.assign(sessao, {
    contexto: null,
    volume: null,
    proximo: 0,
    aoPausar: null,
  });
};
