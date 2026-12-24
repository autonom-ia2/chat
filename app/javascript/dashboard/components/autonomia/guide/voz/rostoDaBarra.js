import { SITUACOES } from './useVozDoGuia';
import { FASES } from './conversaPorVoz';

// O que a barra mostra em cada momento da conversa por voz (#4086). `ar` é a aparência da bolinha, `estado` e `frase`
// são chaves de GUIA_VOZ, e `campo` diz se ela pode escrever ali. A fala de verdade, quando há, entra no lugar da frase.
const QUIETO = 'quieto';

const PARADOS = {
  [SITUACOES.PERMITIR]: {
    ar: QUIETO,
    icone: 'mic',
    estado: 'FALTA_UM_TOQUE',
    frase: 'TOQUE_EM_PERMITIR',
    soEncerrar: true,
  },
  [SITUACOES.SEGREDO]: {
    ar: QUIETO,
    icone: 'mic-off',
    estado: 'NAO_OUVINDO',
    volta: true,
  },
  [SITUACOES.PAUSA]: {
    ar: QUIETO,
    icone: 'mic-off',
    estado: 'EM_PAUSA',
    frase: 'TOQUE_PARA_VOLTAR',
    volta: true,
    destacaVolta: true,
  },
};

const FALANDO_COM_ELA = {
  [FASES.FALANDO]: { ar: 'fala', estado: 'FALANDO' },
  [FASES.OUVINDO]: { ar: 'ouve', icone: 'mic', estado: 'OUVINDO' },
  [FASES.FAZENDO]: { ar: 'faz', icone: 'sparkles', estado: null },
};

const semVoz = ({ semRede, guardou }) => ({
  ar: QUIETO,
  icone: 'keyboard',
  estado: semRede ? 'SEM_INTERNET' : 'CAIU',
  frase: guardou ? 'GUARDEI' : (semRede && 'ESCREVA_AQUI') || 'VOLTA_SOZINHA',
  campo: true,
  longa: true,
});

const FRASE_DO_SEGREDO = {
  chave: 'DIGITE_A_CHAVE',
  senha: 'DIGITE_NA_TELA',
  errada: 'PRECISA_DE_AJUDA',
};

export const rostoDaBarra = estado => {
  if (estado.situacao === SITUACOES.CAIU) return semVoz(estado);
  const parado = PARADOS[estado.situacao];
  if (parado)
    return {
      frase: FRASE_DO_SEGREDO[estado.segredo],
      ...parado,
      longa: estado.situacao === SITUACOES.PAUSA && Boolean(estado.frase),
    };
  return {
    ...(FALANDO_COM_ELA[estado.fase] || FALANDO_COM_ELA[FASES.OUVINDO]),
    frase: estado.escrevendo ? 'FALAR_OU_ESCREVER' : 'PODE_FALAR',
    campo: estado.escrevendo,
    longa: false,
  };
};

// A fala inteira não cabe na barra: fica a frase de agora, a última.
export const fraseDeAgora = texto => {
  if (!texto || !Intl.Segmenter) return texto || '';
  const partes = [
    ...new Intl.Segmenter(undefined, { granularity: 'sentence' }).segment(
      texto
    ),
  ]
    .map(({ segment }) => segment.trim())
    .filter(Boolean);
  const ultima = partes.pop() || '';
  // "Sim." ou "Ok." sozinho não diz nada: vem com a frase de antes.
  return ultima.length < 12 && partes.length
    ? `${partes.pop()} ${ultima}`
    : ultima;
};
