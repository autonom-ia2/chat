// Quem escreve as respostas de um cuidado, rede por rede. O servidor manda, para cada uma,
// { network, caixa, motivo, agente: { id, name, atende_direct }, direct: { id, name } ou null, escolhido }; `motivo` nulo quer dizer que ele pode
// responder agora (a regra é a da Porta).
export const CRIAR = 'criar';

// Onde a IA responde (`modes` do servidor): um, outro ou os dois.
export const NO_COMENTARIO = 'comment';
export const NO_PRIVADO = 'private';

// Sem a chave da conta ou sem a caixa da rede, ninguém recebe nada: nem a mensagem do dono sai.
const TRAVAM_SEMPRE = ['sem_chave', 'sem_caixa', 'outra_conta'];
// O que outro agente não resolve: a tela não oferece a escolha.
const SEM_ESCOLHA = [...TRAVAM_SEMPRE, 'agentes_desligados'];

// O dono resolve na página do próprio agente.
export const RELIGA_NA_PAGINA = ['porta_parada', 'piloto'];

// Vale para a conta inteira, seja qual for a rede ou o agente.
const DA_CONTA = ['sem_chave', 'agentes_desligados'];

// O escolhido na tela vale para todas as redes; o que é da conta ou da caixa continua valendo.
export const comEscolhido = (redes, agentes, escolhido) => {
  const agente = agentes.find(item => item.id === escolhido);
  if (!agente) return redes;
  return redes.map(rede => ({
    ...rede,
    // Na lista da conta, `atende_direct` vale para alguma das redes; aqui, para esta.
    agente: { ...agente, atende_direct: rede.direct?.id === agente.id },
    escolhido: true,
    motivo: SEM_ESCOLHA.includes(rede.motivo) ? rede.motivo : null,
  }));
};

// Sem agente, o privado ainda sai, com a mensagem do dono. No comentário, não há o que responder.
export const trava = (rede, noComentario) =>
  TRAVAM_SEMPRE.includes(rede.motivo) || (Boolean(rede.motivo) && noComentario);

// Nada sai nesta rede, nem a mensagem do dono no privado.
export const semNada = (rede, noPrivado) =>
  TRAVAM_SEMPRE.includes(rede.motivo) || (Boolean(rede.motivo) && !noPrivado);

export const daParaEscolher = redes =>
  redes.some(rede => !SEM_ESCOLHA.includes(rede.motivo));

export const podeSeguir = (redes, noComentario) =>
  redes.some(rede => !trava(rede, noComentario));

// Uma frase só serve para todas as redes.
export const mesmaSituacao = ([primeira, ...outras]) =>
  outras.every(
    rede =>
      rede.motivo === primeira.motivo &&
      (DA_CONTA.includes(rede.motivo) ||
        rede.agente?.id === primeira.agente?.id)
  );

export const semNinguem = redes =>
  redes.every(rede => rede.motivo === 'sem_porta');

const KEY = 'META_ADS_COMMENTS_AI.QUEM';
export const NOMES = { instagram: 'Instagram', facebook: 'Facebook' };
const valores = rede => ({
  name: rede.agente?.name,
  direct: rede.direct?.name,
  rede: NOMES[rede.network],
});

const fraseDaRede = (t, rede, noComentario) => {
  const frase = t(`${KEY}.NA_REDE.${rede.motivo || 'AGENT'}`, valores(rede));
  return rede.motivo && !trava(rede, noComentario)
    ? `${frase} ${t(`${KEY}.OWNER_MESSAGE_THERE`)}`
    : frase;
};

// O escolhido não é quem atende o privado desta caixa: ele escreve a primeira mensagem e para aí.
export const soComeca = rede =>
  Boolean(rede?.escolhido && rede.agente && !rede.agente.atende_direct);

const fraseDoAgente = (t, rede, noPrivado) => {
  if (!soComeca(rede)) return t(`${KEY}.AGENT`, valores(rede));
  if (!noPrivado) return t(`${KEY}.ONLY_COMMENTS`, valores(rede));
  const chave = rede.direct ? 'ONLY_FIRST_DIRECT' : 'ONLY_FIRST';
  return t(`${KEY}.${chave}`, valores(rede));
};

// O que a tela diz de quem responde: uma frase quando vale para todas as redes; senão, uma por rede.
export const frasesDeQuemResponde = (
  t,
  redes,
  {
    noComentario,
    noPrivado,
    privadoLiberado = true,
    podeAbrir = true,
    ligado = false,
  }
) => {
  if (!mesmaSituacao(redes))
    return redes.map(rede => fraseDaRede(t, rede, noComentario));
  const [rede] = redes;
  if (!rede.motivo) return [fraseDoAgente(t, rede, noPrivado)];
  const motivo = t(`${KEY}.MOTIVO.${rede.motivo}`, valores(rede));
  if (!trava(rede, noComentario))
    return semNinguem(redes)
      ? [t(`${KEY}.NO_AGENT`)]
      : [`${motivo} ${t(`${KEY}.OWNER_MESSAGE`)}`];
  if (rede.motivo === 'agentes_desligados' && privadoLiberado)
    return [`${motivo} ${t(`${KEY}.NO_COMMENT`)}`];
  if (!RELIGA_NA_PAGINA.includes(rede.motivo)) return [motivo];
  if (!podeAbrir) return [`${motivo} ${t(`${KEY}.ASK`)}`];
  return [
    `${motivo} ${t(`${KEY}.${ligado ? 'COMO_LIGADO' : 'COMO'}.${rede.motivo}`)}`,
  ];
};
