// #4009 — o que dizer da pessoa próxima quando a IA não está livre para atender. Com uma pessoa na conversa, a IA não
// responde nada, nem o que é da empresa, até a conversa voltar para ela. Esperando a equipe, só o que é da empresa.
// O painel e a pergunta na conversa usam a mesma frase. Devolve [chave, valores] do texto, ou null com a IA livre.
// Sem um agente ligado na caixa (só a IA dos comentários, por exemplo), `temAgente` diz false, e a frase não fala da IA.
import {
  QUEM_ESTA,
  esperandoAEquipe,
  quemEstaComAConversa,
} from 'dashboard/components-next/conversa-canal/atribuir/quemEstaComAConversa';

const EFEITO = 'PAINEL_DO_CONTATO.RELACAO.PROXIMA.EFEITO';

// `caixas`: as caixas do contato com agente, como o servidor diz (caixasComAgente). Sem conversa aberta, vale qualquer uma.
export const temAgente = (caixas, conversa) =>
  conversa
    ? Boolean(caixas?.includes(conversa.inbox_id))
    : Boolean(caixas?.length);

export const quandoAIaNaoAtende = (conversa, meuId) => {
  const quem = quemEstaComAConversa(conversa, meuId);
  if (quem === QUEM_ESTA.MINHA) return [`${EFEITO}.COM_VOCE`, {}];
  if (quem === QUEM_ESTA.COLEGA)
    return [`${EFEITO}.COM_COLEGA`, { quem: conversa.meta.assignee.name }];
  return esperandoAEquipe(conversa) ? [`${EFEITO}.ESPERA`, {}] : null;
};
