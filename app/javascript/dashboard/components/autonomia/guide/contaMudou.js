// A tela aberta não fica sabendo do que o Guia fez pela API (#894). Cada mudança
// feita pelo Guia (executar, confirmar ou desfazer) é avisada aqui com as ações
// que rodaram ("POST labels", "PATCH crm/pipelines/:id"), e só o que elas mudaram
// é lido de novo (#4084): quem cuida disso é o useTelaEmDia, no Dashboard.
import {
  onActivated,
  onBeforeUnmount,
  onDeactivated,
  onMounted,
  watch,
} from 'vue';

const ouvintes = new Set();
const telas = new Set();

export const aoMudarConta = ouvinte => {
  ouvintes.add(ouvinte);
  return () => ouvintes.delete(ouvinte);
};

// Sem as ações (a tarefa em lote não as devolve), qualquer coisa pode ter mudado.
export const avisarContaMudou = (acoes = []) =>
  ouvintes.forEach(ouvinte => ouvinte(acoes));

// As ações de um turno que deram certo. Vazio: o turno não mudou a conta.
export const acoesFeitas = execucao =>
  (Array.isArray(execucao?.passos) ? execucao.passos : [])
    .filter(passo => passo.ok)
    .map(passo => passo.acao);

// O recurso é o caminho da ação, sem o verbo: "crm/pipelines/:id/stages".
export const recursoDaAcao = acao => String(acao || '').split(' ')[1] || '';

export const recursoEhDe = (recurso, familia) =>
  recurso === familia || recurso.startsWith(`${familia}/`);

// A tela que sabe se reler no lugar, sem perder filtro, página nem rolagem.
// `reler` devolve `false` quando desta vez não dá conta sozinha. `ocupada` diz
// que a pessoa está editando ou marcou itens: a releitura espera ela terminar.
export const useContaMudou = (familias, reler, ocupada = () => false) => {
  let ficouParaDepois = false;
  const relerQuandoDer = () => {
    ficouParaDepois = ocupada();
    return ficouParaDepois || reler();
  };
  const tela = { familias, reler: relerQuandoDer, aberta: true };
  watch(ocupada, aindaOcupada => {
    if (!aindaOcupada && ficouParaDepois) relerQuandoDer();
  });
  onMounted(() => telas.add(tela));
  onActivated(() => {
    tela.aberta = true;
  });
  onDeactivated(() => {
    tela.aberta = false;
  });
  onBeforeUnmount(() => telas.delete(tela));
};

// Chama cada tela uma vez só e devolve os recursos que a tela aberta não releu.
export const relerNasTelas = recursos => {
  const cuidados = new Set();
  telas.forEach(tela => {
    const dela = recursos.filter(recurso =>
      tela.familias.some(familia => recursoEhDe(recurso, familia))
    );
    if (!dela.length || tela.reler() === false || !tela.aberta) return;
    dela.forEach(recurso => cuidados.add(recurso));
  });
  return recursos.filter(recurso => !cuidados.has(recurso));
};
