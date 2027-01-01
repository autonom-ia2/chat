import {
  CONNECTION_STATES,
  FAILURE_CAUSES,
  isTransientState,
} from '../../insuranceContract';

// #3704 PR 3/4 — em que pé está o Agente de Cotação que existe, para a aba escolher a tela sem nunca cair na antiga.
//
// Os problemas, na ordem da decisão 5 (o topo mostra só o primeiro; os outros viram aviso no corpo):
//   sem_canal   — ainda não atende em canal nenhum (o agente nasce parado e sem canal);
//   pausado     — tem canal, mas está parado (de propósito ou pelo plano: o aviso do plano entra no encaixe do topo);
//   conexao     — a conexão com o Aggilizador não está pronta (ou não deu para ler);
//   sem_produto — a lista de especialistas veio vazia.
// Sem nenhum, `cotando`. "Pausado" vem antes da conexão: pausado, ele não fala com ninguém, e o "enquanto isso ele
// continua conversando" seria falso. Agente sem canal está sempre parado: o pausado não se soma a ele.
export const PROBLEMAS = ['sem_canal', 'pausado', 'conexao', 'sem_produto'];

// A conexão vista do Agente. A tela é escolhida pela CAUSA antes do status (a mesma regra da aba Conexão): senha só
// com `credential_rejected`, vagas só com `sessions_full`; `offline` sem causa conhecida é o Aggilizador fora.
//   pronta | nao_lida | sem_conexao | conectando | senha | vagas | recusou | caiu | fora | bloqueado | suporte
export const situacaoDaConexao = dados => {
  if (!dados?.status) return 'nao_lida';
  const { status } = dados;
  const causa = dados.failure?.cause;
  if (causa === FAILURE_CAUSES.CREDENTIAL_REJECTED) return 'senha';
  if (causa === FAILURE_CAUSES.SESSIONS_FULL) return 'vagas';
  if (causa === FAILURE_CAUSES.SESSION_LOST) return 'caiu';
  if (
    [FAILURE_CAUSES.PORTAL_UNAVAILABLE, FAILURE_CAUSES.PORTAL_TIMEOUT].includes(
      causa
    )
  ) {
    return 'fora';
  }
  // O Aggilizador não deixa a plataforma entrar (#3955): já está com a gente, e a pessoa não tem o que pedir.
  if (causa === FAILURE_CAUSES.ACCESS_BLOCKED) return 'bloqueado';
  if (causa) return 'suporte';
  if (status === CONNECTION_STATES.NOT_CONFIGURED) return 'sem_conexao';
  // Lendo os produtos de novo ("Conferir agora"): a conexão já foi lida uma vez e continua valendo.
  if (status === CONNECTION_STATES.DISCOVERING && dados.last_capability_scan_at)
    return 'pronta';
  if (isTransientState(status)) return 'conectando';
  // Pronta é o mesmo que o servidor usa para cotar (`Connection#usable?`): `ready`, ou `discovering` já varrida.
  // `degraded` sem causa não cota: cai no suporte, como na aba Conexão.
  if (status === CONNECTION_STATES.READY) return 'pronta';
  if (status === CONNECTION_STATES.OFFLINE) return 'fora';
  if (status === CONNECTION_STATES.AUTH_REQUIRED) return 'recusou';
  return 'suporte';
};

// Os problemas do agente que existe, em ordem. `agente` é o payload do GET /quote_agent (nunca null aqui).
// `paradoPeloPlano` (#3719 PR 3c): a pausa do plano ou a Cotação suspensa também param o agente.
export const problemasDoAgente = ({
  agente,
  produtos,
  conexao,
  paradoPeloPlano = false,
}) => {
  const semCanal = !agente.tem_onde_trabalhar;
  const encontrados = {
    sem_canal: semCanal,
    pausado:
      !semCanal &&
      (paradoPeloPlano || !agente.enabled || agente.status !== 'active'),
    conexao: conexao !== 'pronta',
    sem_produto: !produtos.length,
  };
  return PROBLEMAS.filter(problema => encontrados[problema]);
};
