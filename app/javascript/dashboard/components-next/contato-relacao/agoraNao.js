// #4009 — os contatos em que a pessoa tocou em "Agora não": a pergunta não volta enquanto a página estiver aberta. Nada é
// gravado: para o resto da equipe, e na próxima vez que ela abrir o painel, a pergunta continua valendo.
const contatos = new Set();

export const deixarParaDepois = contactId => contatos.add(contactId);
export const deixadaParaDepois = contactId => contatos.has(contactId);
