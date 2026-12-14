import {
  CONNECTION_STATES,
  FAILURE_CAUSES,
  isTransientState,
} from '../../insuranceContract';

// #3703 PR 3 e PR 5 — qual tela a aba Conexão mostra quando algo não está no caminho feliz: as falhas (vagas ocupadas,
// Aggilizador fora, a conexão caiu, precisa do suporte, algo travou) e quem não pode conectar aqui (quem só vê, a
// conta sem o cofre de senhas). Com a flag ligada, nada daqui cai na aba antiga ("Não quero tela antiga", Rodrigo,
// 12/12/2026).
//
// A CAUSA DECIDE ANTES DO STATUS (Codex r3): `actor: broker` chega para a senha recusada e para as vagas ocupadas, e
// cada uma tem a sua tela. Só depois da causa o `status` decide (conexão fora sem causa registrada).
//
// Devolve `null` quando não é falha nem falta de permissão: o resto do despacho (primeira vez, conectando, pronta)
// continua em `telaPara`. A senha recusada de quem pode digitar a senha nova é do PR 2 e vem antes daqui.

// Os prazos do esboço. O Aggilizador fora e "algo travou": o suporte vira o passo principal depois de 2 horas
// (decisão 7). A sessão que caiu: o servidor tenta entrar de novo em 60 a 90 minutos; passado isso, pedir ajuda.
export const PRAZO_DO_SUPORTE_MS = 2 * 60 * 60 * 1000;
export const PRAZO_DA_SESSAO_MS = 90 * 60 * 1000;

// Telas em que a conexão já cotou e parou: a lista do que a corretora tem fica na tela, parada.
export const TELAS_PARADAS = [
  'vagas',
  'agger_fora',
  'demorando',
  'sessao_caiu',
  'sessao_caiu_passou',
  'conserto_nosso',
  'recusado_sem_motivo',
  'algo_travou',
  'senha_so_ve',
];

// O momento em que um prazo vence, contado de `fora_desde` (a primeira falha desta queda, #3703 S3). Sem a data, não
// há prazo: a tela não inventa um.
export const venceEm = (foraDesde, prazo) => {
  const desde = foraDesde ? new Date(foraDesde).getTime() : NaN;
  return Number.isNaN(desde) ? null : desde + prazo;
};

export const passouDoPrazo = (foraDesde, prazo, agora) => {
  const vence = venceEm(foraDesde, prazo);
  return vence !== null && agora >= vence;
};

const FORA_DO_AR = [
  FAILURE_CAUSES.PORTAL_UNAVAILABLE,
  FAILURE_CAUSES.PORTAL_TIMEOUT,
];

// Pronta, de passagem ou sem conexão: nenhum destes é falha por si.
const semFalhaNoStatus = status =>
  status === CONNECTION_STATES.READY ||
  status === CONNECTION_STATES.NOT_CONFIGURED ||
  isTransientState(status);

export const telaDaFalha = ({
  conexao,
  podeGerenciar,
  podeConectar,
  agora,
}) => {
  const { status } = conexao;
  const causa = conexao.failure?.cause;
  const ator = conexao.failure?.actor;
  const nuncaLida = !conexao.last_capability_scan_at;

  // Sem conexão: quem só vê pede a quem cuida; quem cuida, sem o cofre de senhas, pede ao suporte.
  if (status === CONNECTION_STATES.NOT_CONFIGURED) {
    if (!podeGerenciar) return 'so_ve_primeira';
    return podeConectar ? null : 'sem_cofre';
  }

  const fora = Boolean(causa) || !semFalhaNoStatus(status);
  if (!fora) return null;
  // Tentando de novo (o "Já liberei", o acompanhamento de 30 minutos): os estados de passagem não apagam a falha
  // anterior, e a tela mostra as etapas, não a falha velha.
  if (isTransientState(status)) return 'conectando';

  if (causa === FAILURE_CAUSES.CREDENTIAL_REJECTED) {
    return podeGerenciar ? 'sem_cofre' : 'senha_so_ve';
  }
  if (causa === FAILURE_CAUSES.SESSIONS_FULL) return 'vagas';
  if (
    FORA_DO_AR.includes(causa) ||
    (!causa && status === CONNECTION_STATES.OFFLINE)
  ) {
    if (nuncaLida) return 'primeira_fora';
    return passouDoPrazo(conexao.fora_desde, PRAZO_DO_SUPORTE_MS, agora)
      ? 'demorando'
      : 'agger_fora';
  }
  if (causa === FAILURE_CAUSES.SESSION_LOST) {
    return passouDoPrazo(conexao.fora_desde, PRAZO_DA_SESSAO_MS, agora)
      ? 'sessao_caiu_passou'
      : 'sessao_caiu';
  }
  // A causa é nossa (integração, configuração, consulta) ou o servidor pede uma pessoa (MFA, CAPTCHA): o suporte.
  if (ator === 'autonomia' || status === CONNECTION_STATES.HUMAN_REQUIRED) {
    return 'conserto_nosso';
  }
  // Recusou o acesso sem dizer o motivo (pode ser a senha, o usuário ou o acesso suspenso). Quem pode digita o acesso de
  // novo; sem o cofre, o suporte.
  if (status === CONNECTION_STATES.AUTH_REQUIRED) {
    return podeGerenciar && !podeConectar ? 'sem_cofre' : 'recusado_sem_motivo';
  }
  return 'algo_travou';
};
