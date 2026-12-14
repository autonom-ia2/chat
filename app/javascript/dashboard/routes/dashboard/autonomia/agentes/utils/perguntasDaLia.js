// #3504 PR 4 — as perguntas da Lia (o agente de cotação). O servidor manda o catálogo de cada ramo
// ([{ id, bloco, fixa, tirada }], `QuoteAgent::Perguntas.para_a_tela`) e o texto que a corretora lê é daqui, pelo id.
// A PerguntasEmBlocos (modo catálogo) recebe `texto` e `bloco` já em palavras; o que volta ao servidor são só os ids
// ligados que dá para mudar (a fixa é o mínimo da cotação, e o servidor a recusa na lista).
const NS = 'AGENTS.COTACAO.PERGUNTAS';

export const RAMO_DAS_PERGUNTAS = 'auto';

export const itensDaLia = (t, perguntas = []) =>
  perguntas.map(item => ({
    id: item.id,
    texto: t(`${NS}.ITENS.${item.id}`),
    bloco: t(`${NS}.BLOCOS.${item.bloco}`),
    fixa: Boolean(item.fixa),
    tirada: Boolean(item.tirada),
  }));

export const idsLigados = itens =>
  itens.filter(item => !item.fixa && !item.tirada).map(item => item.id);
