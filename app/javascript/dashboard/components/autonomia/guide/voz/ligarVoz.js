// Liga o navegador ao GPT-Live (#4086): microfone, som, canal de eventos, sinal de vida e queda. O que a conversa
// significa fica em `conversaPorVoz`; a chave e a cobrança, no servidor (`guide/voz`).
import { criarAbaixador } from './abaixarQuandoElaFala';
import { criarConversaPorVoz } from './conversaPorVoz';
import { guardarAFala } from './guardarAFala';

// Por que a voz acabou. Em todos, a conversa continua por escrito.
export const FIM = {
  PESSOA: 'pessoa',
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

const noPrazo = promessa =>
  Promise.race([
    promessa,
    new Promise((_, nao) => {
      setTimeout(() => nao(new Error('sem começo')), COMECO_MS);
    }),
  ]);

export const pedirMicrofone = () =>
  navigator.mediaDevices.getUserMedia(MICROFONE);

// `api`: abrir({ sdp, conversaId }), viva(id, conversaId) e encerrar(id). `som`: o <audio> que toca o Guia.
// `fluxo`: o microfone, de quem chama: ele segue ligado se a voz cair e voltar. `saudacao`: a fala gravada; o que a
// pessoa disser depois dela espera a conexão. `sinal`: um AbortSignal, para desistir a qualquer momento. -> a conversa ligada, ou lança `{ fim }` quando não deu para ligar.
export const ligarVoz = async ({
  api,
  som,
  fluxo,
  saudacao = null,
  sinal,
  perguntar,
  conversaId,
  aoMudar,
  aoAcabar,
}) => {
  let acabou = false;
  let pediu = false;
  let sessaoId = null;
  let conexao = null;
  let contexto = null;
  let conversa = null;
  let telaAcesa = null;
  let semRedeDesde = null;
  let somDaqui = null;
  let desistir = () => {};
  const desistiu = new Promise(sim => {
    desistir = sim;
  });
  const relogios = [];

  // Tela apagada derruba a conversa no iPhone. Sem suporte, segue sem isso. O navegador apaga este pedido quando ela vai
  // para outro aplicativo ou aba, e pode calar o medidor de som: na volta, os dois recomeçam.
  const manterAcesa = async () => {
    if (document.visibilityState !== 'visible') return;
    contexto.resume();
    const nova = await navigator.wakeLock?.request('screen').catch(() => null);
    if (acabou) nova?.release().catch(() => {});
    else telaAcesa = nova;
  };

  const soltar = () => {
    document.removeEventListener('visibilitychange', manterAcesa);
    relogios.forEach(clearInterval);
    conexao?.close();
    contexto?.close();
    telaAcesa?.release().catch(() => {});
    // O <audio> passa de uma ligação para a outra: só solta se ainda é desta.
    if (somDaqui && som.srcObject === somDaqui) {
      som.srcObject = null;
      ajustarVolume(som, 1);
    }
    conversa?.encerrar();
    // O servidor encerra na OpenAI e cobra. Se este aviso se perder, a falta de sinal resolve.
    if (sessaoId) api.encerrar(sessaoId).catch(() => {});
  };

  const acabar = fim => {
    if (acabou) return;
    acabou = true;
    soltar();
    desistir();
    aoAcabar(fim);
  };

  sinal?.addEventListener('abort', () => acabar(FIM.PESSOA));

  const falhar = (fim, recusada) => {
    acabou = true;
    soltar();
    throw Object.assign(new Error(fim), { fim, recusada });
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
          // 404: a voz não é mais desta aba. 401: a pessoa não está mais no painel, e ninguém a atenderia.
          // O resto é rede ou servidor, e quem cuida disso é a conexão.
          if ([401, 404].includes(erro.response?.status)) acabar(FIM.OUTRA_ABA);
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
    contexto = new AudioContext();
    contexto.resume();
    conexao = new RTCPeerConnection();
    const [microfone] = fluxo.getAudioTracks();
    // O fone foi desligado: ninguém mais a ouve por ali.
    microfone.addEventListener('ended', () => acabar(FIM.CAIU));
    const guardada = saudacao && (await guardarAFala(contexto, fluxo));
    const remetente = conexao.addTrack(guardada?.faixa ?? microfone, fluxo);
    saudacao?.then(() => guardada?.guardar());
    const canal = conexao.createDataChannel('oai-events');
    conversa = criarConversaPorVoz({
      enviar: evento =>
        canal.readyState === 'open' && canal.send(JSON.stringify(evento)),
      perguntar,
      aoMudar,
    });

    const chegouOSom = new Promise(chegou => {
      conexao.addEventListener('track', ({ streams, track }) => {
        if (acabou) return;
        somDaqui = streams[0] ?? new MediaStream([track]);
        som.srcObject = somDaqui;
        ajustarVolume(som, 1);
        som.play().catch(() => {});
        chegou();
      });
    });
    const comecou = new Promise(sim => {
      canal.addEventListener('message', ({ data }) => {
        const evento = JSON.parse(data);
        conversa.receber(evento);
        if (evento.type === 'session.started') sim();
        if (evento.type === 'session.closed') acabar(FIM.CAIU);
      });
    });
    conexao.addEventListener('connectionstatechange', () => {
      const estado = conexao.connectionState;
      if (estado === 'failed') acabar(FIM.CAIU);
      semRedeDesde = estado === 'disconnected' ? Date.now() : null;
    });

    await conexao.setLocalDescription(await conexao.createOffer());
    await rotasProntas(conexao);
    if (acabou) return null;
    pediu = true;
    const aberta = await api.abrir({
      sdp: conexao.localDescription.sdp,
      conversaId: conversaId(),
    });
    // Ela encerrou enquanto a sessão abria.
    if (acabou) {
      api.encerrar(aberta.id).catch(() => {});
      return null;
    }
    sessaoId = aberta.id;
    await conexao.setRemoteDescription({ type: 'answer', sdp: aberta.sdp });
    await noPrazo(Promise.race([Promise.all([chegouOSom, comecou]), desistiu]));
    if (acabou) return null;

    // Se a troca falhar, a fala continua saindo pela fila, que já está em dia.
    guardada
      ?.soltar()
      .then(() => remetente.replaceTrack(microfone))
      .then(guardada.parar)
      .catch(() => {});
    cuidarDoSom();
    darSinalDeVida(aberta.batimento);
    vigiar();
    document.addEventListener('visibilitychange', manterAcesa);
    await manterAcesa();
    if (acabou) return null;
  } catch (erro) {
    // `recusada`: este navegador não faz a ligação, o servidor respondeu que não abre, ou abriu e a voz não chega a esta
    // rede. Não foi a internet que caiu.
    return acabou
      ? null
      : falhar(
          FIM.CAIU,
          Boolean(!pediu || erro.response || (sessaoId && navigator.onLine))
        );
  }

  return {
    escrever: conversa.escrever,
    contar: conversa.contar,
    encerrar: () => acabar(FIM.PESSOA),
  };
};
