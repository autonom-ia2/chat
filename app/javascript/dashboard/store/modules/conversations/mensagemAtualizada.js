import { findPendingMessageIndex } from './helpers';

// A provisória (ainda sem resposta do envio) tem um uuid no id e o relógio do computador: não serve para comparar.
const jaGravada = ({ id }) => Number.isInteger(id);

// A ordem da API: a hora e, no mesmo segundo, o número da mensagem.
const veioDepois = (uma, outra) =>
  uma.created_at === outra.created_at
    ? uma.id > outra.id
    : uma.created_at > outra.created_at;

// Onde entra a mensagem de um aviso de atualização (#3346):
// - `conhecida`: já está na memória, ou é mais nova que todas (o aviso dela chegou antes do de criação);
// - `posicao`: falta no meio das carregadas. Abrir a conversa só busca as anteriores à primeira, então entra já;
// - nenhum dos dois: é anterior à primeira da memória. Abrir a conversa ou rolar para cima traz a mensagem da API.
export const lugarDaMensagemAtualizada = (chat, message) => {
  if (findPendingMessageIndex(chat, message) !== -1) return { conhecida: true };

  const posicao = chat.messages.findIndex(
    item => jaGravada(item) && veioDepois(item, message)
  );
  if (posicao === -1) return { conhecida: true };

  return chat.messages.slice(0, posicao).some(jaGravada) ? { posicao } : {};
};
