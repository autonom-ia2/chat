// Liga o navegador ao GPT-Live (#4086): microfone, som, canal de eventos, sinal de vida e queda. O que a conversa
// significa fica em `conversaPorVoz`; a chave e a cobrança, no servidor (`guide/voz`).
import { criarAbaixador } from './abaixarQuandoElaFala';
import { criarConversaPorVoz } from './conversaPorVoz';

// Por que a voz acabou. Em todos, a conversa continua por escrito.
export const FIM = {
  PESSOA: 'pessoa',
  MICROFONE: 'microfone', // a pessoa não liberou, ou não há microfone
  CAIU: 'caiu',
  OUTRA_ABA: 'outra_aba', // outra aba ou aparelho assumiu a voz
  PAUSA: 'pausa',
};

const QUADRO_MS = 20;
const ROTAS_MS = 1500;
const COMECO_MS = 12000;
const SEM_REDE_MS = 6000;
const PAUSA_MS = 60000;
const VOZ_DO_GUIA = 0.006;
const FIM_DA_VOZ_MS = 300;

const MICROFONE = {
  audio: {
    echoCancellation: true,
    noiseSuppression: true,
    autoGainControl: true,
  },
};

const medidor = (contexto, fluxo) => {
  const analisador = contexto.createAnalyser();
  analisador.fftSize = 1024;
  contexto.createMediaStreamSource(fluxo).connect(analisador);
  const quadro = new Float32Array(analisador.fftSize);
  return () => {
    analisador.getFloatTimeDomainData(quadro);
    const soma = quadro.reduce((total, valor) => total + valor * valor, 0);
    return Math.sqrt(soma / quadro.length);
  };
};

// O iPhone ignora `volume` em página web: ali, abaixar é calar.
export const ajustarVolume = (som, volume) => {
  som.volume = volume;
  som.muted = volume < 1 && Math.abs(som.volume - volume) > 0.01;
};

const rotasProntas = conexao =>
  new Promise(pronto => {
    if (conexao.iceGatheringState === 'complete') pronto();
    conexao.addEventListener('icegatheringstatechange', () => {
      if (conexao.iceGatheringState === 'complete') pronto();
    });
    setTimeout(pronto, ROTAS_MS);
  });

// `api`: abrir({ sdp, conversaId }), viva(id, conversaId) e encerrar(id). `som`: o <audio> da barra.
// -> a conversa ligada, ou lança `{ fim }` quando não deu para ligar.
export const ligarVoz = async ({
  api,
  som,
  perguntar,
  conversaId,
  aoMudar,
  aoAcabar,
}) => {
  let acabou = false;
  let sessaoId = null;
  let fluxo = null;
  let conexao = null;
  let contexto = null;
  let conversa = null;
  let telaAcesa = null;
  let semRedeDesde = null;
  const relogios = [];

  const soltar = () => {
    relogios.forEach(clearInterval);
    fluxo?.getTracks().forEach(faixa => faixa.stop());
    conexao?.close();
    contexto?.close();
    telaAcesa?.release().catch(() => {});
    som.srcObject = null;
    conversa?.encerrar();
    // O servidor encerra na OpenAI e cobra. Se este aviso se perder, a falta de sinal resolve.
    if (sessaoId) api.encerrar(sessaoId).catch(() => {});
  };

  const acabar = fim => {
    if (acabou) return;
    acabou = true;
    soltar();
    aoAcabar(fim);
  };

  const falhar = fim => {
    acabou = true;
    soltar();
    throw Object.assign(new Error(fim), { fim });
  };

  const cuidarDoSom = () => {
    const daPessoa = medidor(contexto, fluxo);
    const doGuia = medidor(contexto, som.srcObject);
    const abaixador = criarAbaixador({
      aoMudar: volume => ajustarVolume(som, volume),
    });
    let ultimaVoz = -Infinity;
    relogios.push(
      setInterval(() => {
        const agora = performance.now();
        const voz = doGuia();
        if (voz > VOZ_DO_GUIA) ultimaVoz = agora;
        abaixador.quadro(agora, daPessoa(), voz);
        conversa.somDoGuia(agora - ultimaVoz < FIM_DA_VOZ_MS);
      }, QUADRO_MS)
    );
  };

  const darSinalDeVida = segundos =>
    relogios.push(
      setInterval(async () => {
        try {
          await api.viva(sessaoId, conversaId());
        } catch (erro) {
          // Sem resposta é rede, e quem cuida dela é a conexão. Recusado: a voz não é mais desta aba.
          if (erro.response) acabar(FIM.OUTRA_ABA);
        }
      }, segundos * 1000)
    );

  const vigiar = () =>
    relogios.push(
      setInterval(() => {
        conversa.lembrar();
        if (conversa.paradaHa() > PAUSA_MS) acabar(FIM.PAUSA);
        else if (semRedeDesde && Date.now() - semRedeDesde > SEM_REDE_MS)
          acabar(FIM.CAIU);
      }, 500)
    );

  try {
    fluxo = await navigator.mediaDevices.getUserMedia(MICROFONE);
  } catch {
    return falhar(FIM.MICROFONE);
  }

  try {
    contexto = new AudioContext();
    contexto.resume();
    conexao = new RTCPeerConnection();
    fluxo.getAudioTracks().forEach(faixa => conexao.addTrack(faixa, fluxo));
    const canal = conexao.createDataChannel('oai-events');
    conversa = criarConversaPorVoz({
      enviar: evento =>
        canal.readyState === 'open' && canal.send(JSON.stringify(evento)),
      perguntar,
      aoMudar,
    });

    const chegouOSom = new Promise(chegou => {
      conexao.addEventListener('track', ({ streams, track }) => {
        som.srcObject = streams[0] ?? new MediaStream([track]);
        som.play().catch(() => {});
        chegou();
      });
    });
    const comecou = new Promise((sim, nao) => {
      canal.addEventListener('message', ({ data }) => {
        const evento = JSON.parse(data);
        conversa.receber(evento);
        if (evento.type === 'session.started') sim();
        if (evento.type === 'session.closed') acabar(FIM.CAIU);
      });
      setTimeout(() => nao(new Error('sem começo')), COMECO_MS);
    });
    // Se a oferta falhar antes, ninguém espera por esta promessa.
    comecou.catch(() => {});
    conexao.addEventListener('connectionstatechange', () => {
      const estado = conexao.connectionState;
      if (estado === 'failed') acabar(FIM.CAIU);
      semRedeDesde = estado === 'disconnected' ? Date.now() : null;
    });

    await conexao.setLocalDescription(await conexao.createOffer());
    await rotasProntas(conexao);
    const aberta = await api.abrir({
      sdp: conexao.localDescription.sdp,
      conversaId: conversaId(),
    });
    sessaoId = aberta.id;
    await conexao.setRemoteDescription({ type: 'answer', sdp: aberta.sdp });
    await Promise.all([chegouOSom, comecou]);
    if (acabou) return null;

    cuidarDoSom();
    darSinalDeVida(aberta.batimento);
    vigiar();
    // Tela apagada derruba a conversa no iPhone. Sem suporte, segue sem isso.
    telaAcesa = await navigator.wakeLock?.request('screen').catch(() => null);
  } catch {
    return acabou ? null : falhar(FIM.CAIU);
  }

  return {
    escrever: conversa.escrever,
    falas: conversa.falas,
    encerrar: () => acabar(FIM.PESSOA),
  };
};
