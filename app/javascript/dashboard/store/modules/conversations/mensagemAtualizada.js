import { findPendingMessageIndex } from './helpers';

// A provisória (ainda sem resposta do envio) tem um uuid no id e o relógio do computador: não serve para comparar.
export const jaGravada = ({ id }) => Number.isInteger(id);

// A API ordena pela hora com fração de segundo, e o aviso traz só os segundos: no empate, decide o número da mensagem.
export const veioDepois = (uma, outra) =>
  uma.created_at === outra.created_at
    ? uma.id > outra.id
    : uma.created_at > outra.created_at;

// A busca do histórico parte dela: a provisória não existe no servidor, e a resposta vazia daria a conversa como toda
// carregada (#3359).
export const primeiraGravada = chat => chat.messages.find(jaGravada);

// #3359: o link da busca pode deixar um trecho por buscar, entre a mensagem `lacunaApos` e a gravada seguinte da memória.
export const bordasDaLacuna = ({ messages, lacunaApos }) => {
  const posicao = messages.findIndex(({ id }) => id === lacunaApos);
  return {
    posicao,
    antes: messages[posicao],
    depois: messages.slice(posicao + 1).find(jaGravada),
  };
};

// Entrar agora daria o trecho como buscado até ela.
const naLacuna = (chat, message) => {
  if (!chat.lacunaApos) return false;
  const { antes, depois } = bordasDaLacuna(chat);
  return veioDepois(message, antes) && veioDepois(depois, message);
};

// É anterior à primeira da memória, e ainda há histórico para buscar: abrir a conversa ou rolar para cima traz a mensagem
// da API. Entrar antes disso viraria a referência da busca seguinte e pularia as do meio (#3352).
const vemComOHistorico = (chat, message) => {
  if (naLacuna(chat, message)) return true;
  if (chat.allMessagesLoaded) return false;
  const primeira = primeiraGravada(chat);
  return Boolean(primeira) && veioDepois(primeira, message);
};

// Onde entra a mensagem de um aviso de atualização (#3346):
// - `comoNova`: já está na memória (troca no lugar) ou é mais nova que todas (o aviso dela chegou antes do de criação);
// - `posicao`: falta no meio das carregadas, ou é anterior à primeira de uma conversa toda carregada. Nenhuma busca a
//   traria, então entra já;
// - nenhum dos dois: vem com o histórico.
export const lugarDaMensagemAtualizada = (chat, message) => {
  if (findPendingMessageIndex(chat, message) !== -1) return { comoNova: true };

  const posicao = chat.messages.findIndex(
    item => jaGravada(item) && veioDepois(item, message)
  );
  if (posicao === -1) return { comoNova: true };

  return vemComOHistorico(chat, message) ? {} : { posicao };
};
