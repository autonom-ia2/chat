// #3704 PR 3/4 — a frase e o selo do topo quando o agente existe e tem um problema (decisão 5: o topo mostra só o
// primeiro). O mesmo estado tem o mesmo selo nas duas abas. `null` para os estados que não são daqui.
const NS = 'INSURANCE.AGENTE_NOVO.PROBLEMA';

// A conexão vista do Agente: a frase do topo e o selo (tom ok | esp | mal | neutro).
const DA_CONEXAO = {
  sem_conexao: { frase: 'SEM_CONEXAO', selo: 'FALTA_UM', tom: 'neutro' },
  conectando: { frase: 'CONECTANDO', selo: 'CONECTANDO', tom: 'neutro' },
  senha: { frase: 'PAROU', selo: 'PARADO', tom: 'mal' },
  vagas: { frase: 'PAROU', selo: 'PARADO', tom: 'mal' },
  recusou: { frase: 'PAROU', selo: 'PARADO', tom: 'mal' },
  caiu: { frase: 'CAIU', selo: 'ENTRANDO', tom: 'esp' },
  fora: { frase: 'FORA', selo: 'ESPERANDO', tom: 'esp' },
  // Vale para quem cotava e para quem nunca conectou: a frase não diz que parou.
  bloqueado: { frase: 'BLOQUEADO', selo: 'COM_O_SUPORTE', tom: 'esp' },
  suporte: { frase: 'PAROU', selo: 'SUPORTE', tom: 'esp' },
  nao_lida: { frase: 'NAO_LIDA', selo: 'SEM_CONFIRMACAO', tom: 'neutro' },
};

export const topoDoProblema = ({ estado, conexao, problemas, agente, t }) => {
  const com = { agente };
  const selo = (chave, tom) => ({ texto: t(`${NS}.SELO.${chave}`), tom });
  switch (estado) {
    case 'sem_canal': {
      // Sem canal e sem o Aggilizador: os dois passos que faltam.
      const doisPassos =
        problemas.includes('conexao') && conexao === 'sem_conexao';
      return {
        frase: t(`${NS}.FRASE.SEM_CANAL`, com),
        selo: selo(doisPassos ? 'FALTAM_DOIS' : 'FALTA_UM', 'neutro'),
      };
    }
    case 'pausado':
      return {
        frase: t(`${NS}.FRASE.PAUSA`, com),
        selo: selo('PAUSA', 'neutro'),
      };
    case 'conexao': {
      const doEstado = DA_CONEXAO[conexao] || DA_CONEXAO.suporte;
      return {
        frase: t(`${NS}.FRASE.${doEstado.frase}`, com),
        selo: selo(doEstado.selo, doEstado.tom),
      };
    }
    case 'sem_produto':
      return {
        frase: t(`${NS}.FRASE.SEM_PRODUTO`, com),
        selo: selo('SUPORTE', 'esp'),
      };
    default:
      return null;
  }
};
