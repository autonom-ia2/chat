import { findPendingMessageIndex } from './helpers';

// A provisória (ainda sem resposta do envio) tem um uuid no id e o relógio do computador: não serve para comparar.
const jaGravada = ({ id }) => Number.isInteger(id);

// A API ordena pela hora com fração de segundo, e o aviso traz só os segundos: no empate, decide o número da mensagem.
const veioDepois = (uma, outra) =>
  uma.created_at === outra.created_at
    ? uma.id > outra.id
    : uma.created_at > outra.created_at;

// Onde entra a mensagem de um aviso de atualização (#3346):
// - `comoNova`: já está na memória (troca no lugar) ou é mais nova que todas (o aviso dela chegou antes do de criação);
// - `posicao`: falta no meio das carregadas, ou é anterior à primeira de uma conversa toda carregada. Nenhuma busca a
//   traria, então entra já;
// - nenhum dos dois: é anterior à primeira, e ainda há histórico para buscar. Abrir a conversa ou rolar para cima traz a
//   mensagem da API, menos a gravada com data retroativa, que a busca por número pode pular (#3352).
export const lugarDaMensagemAtualizada = (chat, message) => {
  if (findPendingMessageIndex(chat, message) !== -1) return { comoNova: true };

  const posicao = chat.messages.findIndex(
    item => jaGravada(item) && veioDepois(item, message)
  );
  if (posicao === -1) return { comoNova: true };

  const nadaABuscar =
    chat.allMessagesLoaded || chat.messages.slice(0, posicao).some(jaGravada);
  return nadaABuscar ? { posicao } : {};
};
