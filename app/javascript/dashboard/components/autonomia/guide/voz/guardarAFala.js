// O que a pessoa fala enquanto a voz ainda conecta não se perde (#4086): o som do microfone espera numa fila e sai
// assim que a conversa começa. A fila alcança o presente pulando os silêncios, sem acelerar a voz de ninguém.
const SILENCIO = 0.008;
// Uma pausa curta faz parte da fala: só o que passa disto é pulado.
const PAUSA_S = 0.15;

// Como texto, para não depender do empacotador (o AudioWorklet precisa de um arquivo próprio).
const CODIGO = `
class GuardaAFala extends AudioWorkletProcessor {
  constructor() {
    super();
    this.fila = [];
    this.guardando = false;
    this.solta = false;
    this.parada = false;
    this.avisou = false;
    this.calada = 0;
    this.port.onmessage = ({ data }) => Object.assign(this, data);
  }
  sair() {
    while (this.fila.length > 1) {
      const quadro = this.fila.shift();
      this.calada = quadro.nivel < ${SILENCIO} ? this.calada + quadro.som.length : 0;
      if (this.calada < sampleRate * ${PAUSA_S}) return quadro.som;
    }
    if (!this.avisou) this.port.postMessage('em dia');
    this.avisou = true;
    return this.fila.length ? this.fila.shift().som : null;
  }
  process([entrada], [saida]) {
    if (this.parada) return false;
    const canal = entrada[0];
    if (canal && this.guardando) {
      const soma = canal.reduce((total, valor) => total + valor * valor, 0);
      this.fila.push({ som: canal.slice(), nivel: Math.sqrt(soma / canal.length) });
    }
    const som = this.solta && this.sair();
    if (som) saida[0].set(som);
    return true;
  }
}
registerProcessor('guarda-a-fala', GuardaAFala);
`;

// -> { faixa, guardar, soltar, parar }. `faixa` vai para a conexão no lugar da do microfone. `soltar` resolve quando a fila
// acabou e o microfone pode seguir direto. `null` onde o navegador não tem AudioWorklet.
export const guardarAFala = async (contexto, fluxo) => {
  if (!contexto.audioWorklet) return null;
  const url = URL.createObjectURL(
    new Blob([CODIGO], { type: 'application/javascript' })
  );
  try {
    await contexto.audioWorklet.addModule(url);
  } catch {
    return null;
  } finally {
    URL.revokeObjectURL(url);
  }
  const no = new AudioWorkletNode(contexto, 'guarda-a-fala', {
    outputChannelCount: [1],
  });
  const saida = contexto.createMediaStreamDestination();
  contexto.createMediaStreamSource(fluxo).connect(no);
  no.connect(saida);
  return {
    faixa: saida.stream.getAudioTracks()[0],
    guardar: () => no.port.postMessage({ guardando: true }),
    soltar: () =>
      new Promise(emDia => {
        no.port.onmessage = () => emDia();
        no.port.postMessage({ solta: true });
      }),
    parar: () => {
      no.port.postMessage({ parada: true });
      no.disconnect();
    },
  };
};
