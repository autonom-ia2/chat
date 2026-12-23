// #4009 — quem atende a pessoa próxima. Com uma pessoa na conversa, a IA não responde nada, nem o que é da empresa, até a
// conversa voltar para ela. Esperando a equipe, só o que é da empresa.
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

export const comUmaPessoa = conversa =>
  [QUEM_ESTA.MINHA, QUEM_ESTA.COLEGA].includes(
    quemEstaComAConversa(conversa, null)
  );

// Sem agente na caixa ninguém passa a conversa adiante: quem pegar responde.
export const comNinguem = conversa =>
  Boolean(conversa) &&
  quemEstaComAConversa(conversa, null) === QUEM_ESTA.NINGUEM;

export const iaLivre = conversa =>
  !comUmaPessoa(conversa) && !esperandoAEquipe(conversa);

// Sem agente na caixa, a conversa pessoal segue quem marcou. Devolve [chave, valores] do texto.
export const quemRespondeSemAgente = (marcadaPor, meuId) => {
  if (!marcadaPor) return [`${EFEITO}.SEM_AGENTE.SAIU`, {}];
  return marcadaPor.id === meuId
    ? [`${EFEITO}.SEM_AGENTE.VOCE`, {}]
    : [`${EFEITO}.SEM_AGENTE.COLEGA`, { quem: marcadaPor.name }];
};
