import { reactive, readonly } from 'vue';
import api from './api';
import { emPedacos, FASES } from './conversaPorVoz';
import { calarGravada, falarGravada, FALAS } from './falaGravada';
import { paraFalar } from './falaPorFrase';
import { FIM, ligarVoz, pedirMicrofone } from './ligarVoz';
import { escrevendoAgora } from '../telaEmUso';

// A conversa por voz com o Guia, uma só para a aba inteira (#4086): ela segue a pessoa entre as telas. A barra
// (BarraDaVoz) mostra o que está aqui; quem faz o que ela pede é o Guia do texto, que o painel entrega em `ligarMotor`.
export const SITUACOES = {
  DESLIGADA: 'desligada',
  PERMITIR: 'permitir', // o navegador está pedindo o microfone
  LIGANDO: 'ligando',
  LIGADA: 'ligada',
  SEGREDO: 'segredo', // ela digita uma senha ou chave, e ninguém ouve
  PAUSA: 'pausa',
  CAIU: 'caiu', // volta sozinha; enquanto isso, ela escreve
  FIM: 'fim',
};
export const MICROFONE = {
  LIVRE: 'livre',
  DESLIGADO: 'desligado',
  PASSOS: 'passos', // o navegador não pergunta de novo: só ela liga, nos ajustes dele
  SEM_VOZ: 'sem_voz', // o microfone abriu, mas a voz não: a conversa segue por escrito
};

const PARADA = [SITUACOES.DESLIGADA, SITUACOES.FIM];
const SEM_VOZ = [SITUACOES.CAIU, SITUACOES.PAUSA, SITUACOES.LIGANDO];
const ESPERA_PELA_PERGUNTA_MS = 400;
const RELIGAR_MS = [1000, 2000, 4000, 8000, 15000, 30000];
const FIM_NA_TELA_MS = 10000;
// Seguidas. Menos que isso pode ser um tropeço do servidor; daí em diante, esperar não adianta. Quem já conversava espera
// mais: meio minuto.
const MAX_RECUSAS = { AO_LIGAR: 3, NA_VOLTA: RELIGAR_MS.length };

const NO_SEGREDO =
  'A pessoa vai digitar uma senha ou chave na tela, e você não está ouvindo. Diga em uma frase para digitar no campo da tela e que, se precisar de ajuda, é só tocar em Voltar a falar.';
const NAO_DEU =
  'O pedido que a pessoa fez antes de a voz cair não deu certo. Diga isso em uma frase: ';
const DE_ANTES =
  'O pedido que a pessoa fez antes de a voz cair ficou pronto. Conte em uma ou duas frases: ';

const INICIAL = {
  situacao: SITUACOES.DESLIGADA,
  fase: FASES.CONECTANDO,
  quem: null,
  frase: '',
  // A fala fixa que vale enquanto ninguém disse nada: a saudação ou o "Voltei!".
  fala: FALAS.OI,
  escrevendo: false,
  // O que ela digita sem ninguém ouvir: 'chave', 'senha', ou 'errada' quando não funcionou.
  segredo: '',
  semRede: false,
  guardou: false,
};
const estado = reactive({
  ...INICIAL,
  emLigacao: false,
  microfone: MICROFONE.LIVRE,
  // Quantas vezes ela tentou e o microfone ou a voz não abriu.
  recusas: 0,
  // O que o Guia está fazendo no pedido em curso, na mesma frase do painel.
  passo: '',
  // Quantas vezes a internet caiu.
  quedas: 0,
});
// `semRede` só muda com o aviso do navegador, que chega um instante depois da queda.
const semInternet = () => estado.semRede || !navigator.onLine;

let motor = null;
let som = null;
let fluxo = null;
let voz = null;
// Cada conversa tem um número e cada ligação dela, um AbortController: o que chega de uma que já acabou não vale mais.
let conversa = 0;
let ligacao = null;
let tentando = null;
let tentativas = 0;
let recusadas = 0;
let maxRecusas = MAX_RECUSAS.AO_LIGAR;
let relogio = null;
let pedidos = 0;
// O que ela pediu e ainda não chegou ao Guia: { pedido, lugar, antes }, com a tela em que ela pediu e, se já tentou ir, a
// tentativa (`usePonteDaVoz`). Sai na ordem, e só sai da fila quem chegou.
let guardados = [];
let mandando = null;

// O que a voz caída deixou de contar: fica escrito na barra e é dito quando ela volta.
let porContar = [];
// Muda quando ela encerra. A pausa e a volta dela são a mesma conversa: a resposta que ainda vinha continua valendo.
let assunto = 0;
// Quantas coisas da tela a voz já contou.
let recados = 0;

const ligada = () => estado.situacao === SITUACOES.LIGADA;

const parar = microfone =>
  microfone?.getTracks().forEach(faixa => faixa.stop());

const soltarMicrofone = () => {
  parar(fluxo);
  fluxo = null;
};

const ouvir = sim =>
  fluxo?.getAudioTracks().forEach(faixa => {
    faixa.enabled = sim;
  });

const daVez = () => {
  const minha = conversa;
  return () => minha === conversa;
};

const mostrar = texto =>
  Object.assign(estado, { quem: 'guia', frase: paraFalar(texto) });

const comecar = situacao => {
  conversa += 1;
  clearTimeout(relogio);
  tentativas = 0;
  recusadas = 0;
  maxRecusas = MAX_RECUSAS.AO_LIGAR;
  Object.assign(estado, INICIAL, {
    situacao,
    escrevendo: estado.escrevendo,
    semRede: !navigator.onLine,
    guardou: guardados.length > 0,
  });
};

const desligar = (situacao = SITUACOES.DESLIGADA, mesmaConversa = false) => {
  if (!mesmaConversa) {
    assunto += 1;
    porContar = [];
  }
  estado.escrevendo = false;
  comecar(situacao);
  calarGravada();
  voz?.encerrar();
  voz = null;
  ligacao?.abort();
  soltarMicrofone();
};

// O que ela escreveu sem internet é desta conversa: em outra, ou em outra conta, não vai. Encerrar não apaga. O que a
// voz tinha a contar também é daqui.
const esquecerGuardados = () => {
  porContar = [];
  guardados = [];
  estado.guardou = false;
};

const deixarParaContar = (texto, escrito) => {
  porContar.push({ texto, escrito });
  mostrar(escrito);
};
const mostrarOQueFicou = () => {
  if (porContar.length) mostrar(porContar[porContar.length - 1].escrito);
};

// O pedido vai para o Guia. Se a voz caiu enquanto ele trabalhava, o resultado aparece na barra, ou é contado quando ela
// já voltou. `daVoz`: a ligação que pediu; enquanto ela durar, quem conta é ela mesma.
const perguntar = async (
  pedido,
  { andar, daVoz, lugar = motor.lugar(), antes } = {}
) => {
  const fila = guardados;
  const deAgora = assunto;
  const vale = () => deAgora === assunto;
  const conversando = () => vale() && !PARADA.includes(estado.situacao);
  // Em pausa, ela está numa ligação: a resposta chega sem trocar a tela dela.
  const podeLevar = () => conversando() && estado.situacao !== SITUACOES.PAUSA;
  const entregar = (texto, comeco) => {
    // Encerrada a conversa, a resposta fica só no painel: a próxima não começa contando a de antes.
    if (!conversando() || !texto || (voz && daVoz === ligacao)) return;
    // A voz conta em uma ou duas frases: o começo basta, e a resposta inteira está escrita.
    const recado = comeco + (emPedacos(paraFalar(texto))[0] || '');
    if (voz) voz.contar(recado);
    else deixarParaContar(recado, texto);
  };
  const tentar = async anterior => {
    try {
      const texto = await motor.perguntar(
        pedido,
        andar,
        podeLevar,
        lugar,
        anterior
      );
      entregar(texto, DE_ANTES);
      return texto;
    } catch (erro) {
      if (!erro.antes || fila !== guardados) {
        entregar(erro.message, NAO_DEU);
        throw erro;
      }
      // A internet voltou antes de a ida cair: vai de novo agora, sem esperar a fila. Um "Para" não pode esperar o
      // trabalho que ele para.
      if (!semInternet()) return tentar(erro.antes);
      // Vai sozinho quando ela voltar: a voz que continuou ligada não diz que falhou nem convida a pedir de novo.
      guardados.unshift({ pedido, lugar, antes: erro.antes });
      estado.guardou = true;
      return null;
    }
  };
  pedidos += 1;
  return tentar(antes);
};

let religar = () => {};

const marcarAVolta = () => {
  const espera = RELIGAR_MS[Math.min(tentativas, RELIGAR_MS.length - 1)];
  clearTimeout(relogio);
  relogio = setTimeout(() => religar(), espera);
};

const cair = () => {
  const jaCaida = estado.situacao === SITUACOES.CAIU;
  voz = null;
  if (estado.situacao === SITUACOES.SEGREDO) return;
  // Ninguém ouve até a volta. O microfone não se fecha: abrir de novo faria o navegador perguntar outra vez.
  ouvir(false);
  estado.situacao = SITUACOES.CAIU;
  estado.escrevendo = true;
  // Uma volta que falha não tira da barra o que ela está lendo ou acabou de escrever.
  if (!jaCaida) {
    Object.assign(estado, { quem: null, frase: '' });
    mostrarOQueFicou();
  }
  marcarAVolta();
  tentativas += 1;
};

const acabou = fim => {
  if (fim === FIM.CAIU) {
    cair();
    return;
  }
  voz = null;
  if (fim === FIM.OUTRA_ABA) {
    desligar();
    return;
  }
  if (fim !== FIM.PAUSA) return;
  soltarMicrofone();
  if (estado.situacao !== SITUACOES.SEGREDO)
    Object.assign(estado, { situacao: SITUACOES.PAUSA, quem: null, frase: '' });
};

// A conversa segue no Guia escrito, com um recado no fim dela.
const seguirPorEscrito = microfone => {
  desligar();
  estado.microfone = microfone;
  estado.recusas += 1;
  motor.abrirPainel();
};

// Ela está digitando uma senha ou chave: ninguém ouve, nem se a voz acabou de ligar ou de voltar.
const calarNoSegredo = () => {
  estado.situacao = SITUACOES.SEGREDO;
  voz.contar(NO_SEGREDO);
};

// Escrevendo, ela não é interrompida: a barra manda o que ela escreve, e a próxima recusa decide. -> se foi para o escrito.
const naoAbriu = recusada => {
  recusadas = recusada ? recusadas + 1 : 0;
  if (recusadas < maxRecusas || estado.segredo || escrevendoAgora())
    return false;
  seguirPorEscrito(MICROFONE.SEM_VOZ);
  return true;
};

const ligar = async saudacao => {
  ligacao?.abort();
  ligacao = new AbortController();
  const minha = ligacao;
  tentando = minha;
  const daLigacao = () => !minha.signal.aborted;
  try {
    const nova = await ligarVoz({
      api,
      som,
      fluxo,
      saudacao,
      sinal: minha.signal,
      perguntar: (pedido, andar, lugar, antes) =>
        perguntar(pedido, { andar, daVoz: minha, lugar, antes }),
      conversaId: () => motor.conversaId(),
      aoMudar: mudanca => daLigacao() && Object.assign(estado, mudanca),
      aoAcabar: fim => daLigacao() && acabou(fim),
    });
    if (!daLigacao()) {
      nova?.encerrar();
      return false;
    }
    voz = nova;
    if (!nova) {
      // Caiu antes de terminar de abrir: a volta esperou por esta tentativa, e pode ter passado da hora.
      if (estado.situacao === SITUACOES.CAIU && !naoAbriu(!semInternet()))
        marcarAVolta();
      return false;
    }
    tentativas = 0;
    recusadas = 0;
    maxRecusas = MAX_RECUSAS.NA_VOLTA;
    if (estado.segredo) calarNoSegredo();
    else {
      estado.situacao = SITUACOES.LIGADA;
      ouvir(true);
    }
    return true;
  } catch ({ recusada }) {
    if (daLigacao() && !naoAbriu(recusada)) cair();
    return false;
  } finally {
    if (tentando === minha) tentando = null;
  }
};

const contarOQueFicou = () => {
  if (!porContar.length || !voz) return false;
  voz.contar(porContar.map(({ texto }) => texto).join(' '));
  porContar = [];
  return true;
};

religar = async () => {
  if (estado.situacao !== SITUACOES.CAIU || !navigator.onLine || tentando)
    return;
  const vale = daVez();
  try {
    // O fone desligado leva o microfone junto: a volta é pelo que o aparelho tem agora.
    if (fluxo?.getAudioTracks().some(faixa => faixa.readyState === 'ended'))
      soltarMicrofone();
    if (!fluxo) {
      const novo = await pedirMicrofone();
      // Ela encerrou, ou outra volta já abriu o microfone: este não fica ligado.
      if (!vale() || fluxo) {
        parar(novo);
        return;
      }
      fluxo = novo;
    }
  } catch {
    if (vale()) cair();
    return;
  }
  // Também na volta, só ouve com a conversa ligada.
  ouvir(false);
  const jaContou = recados;
  if (!(await ligar()) || !ligada()) return;
  if (contarOQueFicou()) return;
  Object.assign(estado, { fala: FALAS.VOLTEI, quem: null, frase: '' });
  // A voz já está falando do cartão que espera o toque.
  if (recados !== jaContou) return;
  falarGravada(FALAS.VOLTEI, motor.idioma());
};

const microfoneLiberado = async () => {
  try {
    const { state } = await navigator.permissions.query({ name: 'microphone' });
    return state === 'granted';
  } catch {
    return false;
  }
};

const semMicrofone = () => {
  const jaTentou = [MICROFONE.DESLIGADO, MICROFONE.PASSOS].includes(
    estado.microfone
  );
  seguirPorEscrito(jaTentou ? MICROFONE.PASSOS : MICROFONE.DESLIGADO);
};

const conversar = async () => {
  if (!PARADA.includes(estado.situacao) || estado.emLigacao) return;
  pedidos = 0;
  som = som ?? new Audio();
  comecar(SITUACOES.LIGANDO);
  estado.fase = FASES.FALANDO;
  const vale = daVez();
  const saudar = () => falarGravada(FALAS.OI, motor.idioma());

  const liberado = await microfoneLiberado();
  if (!vale()) return;
  let saudacao = liberado ? saudar() : null;
  if (liberado) motor.fecharPainel();
  else
    relogio = setTimeout(() => {
      motor.fecharPainel();
      estado.situacao = SITUACOES.PERMITIR;
      falarGravada(FALAS.PERMITIR, motor.idioma());
    }, ESPERA_PELA_PERGUNTA_MS);

  let novo;
  try {
    novo = await pedirMicrofone();
  } catch {
    clearTimeout(relogio);
    if (vale()) semMicrofone();
    return;
  }
  clearTimeout(relogio);
  if (!vale()) {
    parar(novo);
    return;
  }
  fluxo = novo;
  if (estado.segredo) ouvir(false);
  estado.microfone = MICROFONE.LIVRE;
  estado.situacao = SITUACOES.LIGANDO;
  motor.fecharPainel();
  saudacao = saudacao ?? saudar();
  // Daqui em diante o que ela disser já vale: fica guardado até a conexão terminar.
  saudacao.then(() => {
    if (vale() && estado.situacao === SITUACOES.LIGANDO)
      estado.fase = FASES.OUVINDO;
  });
  if ((await ligar(saudacao)) && ligada()) contarOQueFicou();
};

// Saiu do campo da senha, ou ela já foi conferida. Se a voz acabou enquanto isso, quem liga de novo é a pessoa.
const saiuDoSegredo = () => {
  if (!estado.segredo) return;
  estado.segredo = '';
  ouvir(estado.situacao !== SITUACOES.CAIU);
  if (estado.situacao !== SITUACOES.SEGREDO) return;
  if (!voz) soltarMicrofone();
  Object.assign(estado, {
    situacao: voz ? SITUACOES.LIGADA : SITUACOES.PAUSA,
    quem: null,
    frase: '',
  });
  // A voz voltou enquanto ela digitava a senha: agora ela ouve.
  contarOQueFicou();
};

const voltarAFalar = () => {
  if (estado.situacao === SITUACOES.SEGREDO && voz) {
    saiuDoSegredo();
    return;
  }
  // O que aconteceu na pausa a voz conta quando volta.
  desligar(SITUACOES.DESLIGADA, true);
  conversar();
};

// Um de cada vez, na ordem em que ela escreveu. Outra conta ou conversa nova troca a fila, e esta para.
const mandarGuardados = async () => {
  const fila = guardados;
  if (!fila.length || mandando === fila) return;
  mandando = fila;
  const seguinte = async () => {
    if (fila !== guardados || !fila.length || semInternet()) return;
    const { pedido, lugar, antes } = fila.shift();
    estado.guardou = fila.length > 0;
    // A rede voltou antes de a voz cair: ela conta, como o que se escreve na barra.
    if (ligada() && voz) await voz.escrever(pedido, lugar, antes);
    else await perguntar(pedido, { lugar, antes }).catch(() => {});
    await seguinte();
  };
  await seguinte();
  if (mandando === fila) mandando = null;
};

// O que ela escreve na barra. Sem internet, fica guardado e vai sozinho.
const escrever = async pedido => {
  if (estado.semRede) {
    pedidos += 1;
    guardados.push({ pedido, lugar: motor.lugar() });
    estado.guardou = true;
    return;
  }
  if (ligada() && voz) {
    voz.escrever(pedido);
    return;
  }
  // Ela leu o que estava escrito e seguiu em frente: a voz não volta a isso.
  porContar = [];
  Object.assign(estado, { quem: 'pessoa', frase: pedido });
  await perguntar(pedido).catch(() => {});
};

// Ela atendeu uma ligação: o Guia não ouve o cliente nem fala por cima. Um toque traz a conversa de volta, e a resposta
// que ainda vinha aparece escrita na barra.
const pausar = () => {
  if ([...PARADA, SITUACOES.PAUSA].includes(estado.situacao)) return;
  if (!voz) {
    desligar(SITUACOES.PAUSA, true);
    mostrarOQueFicou();
    return;
  }
  calarGravada();
  voz.encerrar();
  voz = null;
  ligacao?.abort();
  soltarMicrofone();
  Object.assign(estado, {
    situacao: SITUACOES.PAUSA,
    segredo: '',
    quem: null,
    frase: '',
  });
};

const encerrar = () => {
  const conversou = pedidos > 0;
  // O que ela escreveu sem internet ainda vai, como a barra prometeu. A resposta fica no painel.
  desligar(conversou ? SITUACOES.FIM : SITUACOES.DESLIGADA);
  if (conversou) relogio = setTimeout(desligar, FIM_NA_TELA_MS);
};

window.addEventListener('offline', () => {
  estado.semRede = true;
  estado.quedas += 1;
});
window.addEventListener('online', () => {
  estado.semRede = false;
  mandarGuardados();
  // A despedida tem o próprio relógio, e sai da tela na hora dela.
  if (estado.situacao !== SITUACOES.CAIU) return;
  clearTimeout(relogio);
  religar();
});

export const useVozDoGuia = () => ({
  estado: readonly(estado),
  // O que ela disse sem internet ainda não saiu, ou não teve resposta.
  pedidoACaminho: () => guardados.length > 0 || mandando === guardados,
  esquecerGuardados,
  // Quem faz: { perguntar, lugar, conversaId, idioma, abrirPainel, fecharPainel }.
  ligarMotor: novo => {
    motor = novo;
  },
  mostrarPasso: passo => {
    estado.passo = passo;
  },
  conversar,
  encerrar,
  desligar: () => desligar(),
  // Com ela numa ligação, o Guia também não começa a ouvir.
  mudouALigacao: emLigacao => {
    estado.emLigacao = emLigacao;
    if (emLigacao) pausar();
  },
  pararDeOuvir: pausar,
  escrever,
  voltarAFalar,
  abrirCampo: () => {
    estado.escrevendo = true;
  },
  // Algo aconteceu na tela (ela tocou em Mandar, a chave funcionou): a voz conta. Sem voz, a barra mostra `escrito`.
  contar: (texto, escrito) => {
    if (voz) {
      recados += 1;
      voz.contar(texto);
    } else if (escrito && SEM_VOZ.includes(estado.situacao))
      deixarParaContar(texto, escrito);
  },
  // O que vale só enquanto espera por ela: a voz caída não guarda para dizer depois, quando já pode ter sido respondido.
  escreverNaBarra: escrito => {
    if (!voz && SEM_VOZ.includes(estado.situacao)) mostrar(escrito);
  },
  // Ela entrou num campo de senha ou chave: o microfone se cala antes da primeira tecla.
  entrouNoSegredo: segredo => {
    if (PARADA.includes(estado.situacao)) return;
    estado.segredo = segredo;
    ouvir(false);
    if (ligada() && voz) calarNoSegredo();
  },
  saiuDoSegredo,
  segredoErrado: () => {
    estado.segredo = 'errada';
  },
});
