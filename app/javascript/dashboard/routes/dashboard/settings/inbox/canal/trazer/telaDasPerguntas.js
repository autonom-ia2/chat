// #4012 — qual tela das perguntas prontas aparece, a partir do que o servidor diz. Sem componente aqui, para testar cada caso.
export const LIMITE_DA_PERGUNTA = 80;
export const QUANTAS_PERGUNTAS = 4;

export const TELAS = {
  LENDO: 'lendo',
  CAIU: 'caiu',
  NAO_LEU: 'nao_leu',
  JA_TEM: 'ja_tem',
  SUGESTAO: 'sugestao',
  PUBLICANDO: 'publicando',
  NO_AR: 'no_ar',
  NAO_ENTROU: 'nao_entrou',
  RECUSOU: 'recusou',
  RECUSOU_DE_NOVO: 'recusou_de_novo',
  MUDOU_FORA: 'mudou_fora',
  RETIRADA: 'retirada',
};

const DO_ESTADO = {
  publicando: TELAS.PUBLICANDO,
  publicada: TELAS.NO_AR,
  falhou: TELAS.NAO_ENTROU,
  mudou_fora: TELAS.MUDOU_FORA,
  retirada: TELAS.RETIRADA,
};

// `leitura`: '' (ainda lendo), 'ok', 'falhou' ou 'entrar'. O que já publicamos não depende da leitura para aparecer; quem
// nunca publicou precisa dela, para nada dele ser apagado sem querer.
export const telaDasPerguntas = ({ dados, leitura, caiu = false }) => {
  if (caiu || leitura === 'entrar') return TELAS.CAIU;
  if (!leitura) return TELAS.LENDO;
  if (!dados) return TELAS.NAO_LEU;
  if (dados.estado === 'recusada')
    return dados.recusas > 1 || !dados.sugestao.length
      ? TELAS.RECUSOU_DE_NOVO
      : TELAS.RECUSOU;
  if (DO_ESTADO[dados.estado]) return DO_ESTADO[dados.estado];
  if (leitura === 'falhou') return TELAS.NAO_LEU;
  return dados.no_instagram?.length ? TELAS.JA_TEM : TELAS.SUGESTAO;
};

// As que estão no Instagram agora, para as telas que mostram as de lá.
const COM_AS_DE_LA = [TELAS.JA_TEM, TELAS.MUDOU_FORA];
export const estaNoInstagram = (tela, dados) =>
  tela === TELAS.NO_AR ||
  COM_AS_DE_LA.includes(tela) ||
  (tela === TELAS.CAIU && ['publicada', 'mudou_fora'].includes(dados?.estado));

export const perguntasDaTela = (tela, dados) => {
  if (!dados) return [];
  if (COM_AS_DE_LA.includes(tela)) return dados.no_instagram || [];
  return tela === TELAS.RECUSOU ? dados.sugestao : dados.daqui;
};

// O que a tela diz de cada resposta ao tirar. Só dizemos que elas continuam lá quando vimos.
export const FALHA_DE_TIRAR = {
  saiu: '',
  entrar: '',
  mudaram: '',
  nao_vimos: 'TIRANDO.NAO_VIU',
  continuam: 'TIRANDO.CONTINUAM',
  nao_sabemos: 'TIRANDO.SEM_SABER',
};

// Sempre quatro campos: o que ficar em branco não vai.
export const emQuatroCampos = perguntas =>
  Array.from(
    { length: QUANTAS_PERGUNTAS },
    (_, indice) => perguntas[indice] || ''
  );

export const preenchidas = campos =>
  campos.map(campo => campo.trim()).filter(Boolean);

// A que já está no Instagram passa mesmo maior: o limite é nosso, e ela já foi aceita lá.
export const comprida = (campo, aceitas = []) =>
  [...campo.trim()].length > LIMITE_DA_PERGUNTA &&
  !aceitas.includes(campo.trim());
