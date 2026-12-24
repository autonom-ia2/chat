// #4083 — cada mensagem ao Guia ou ao Copiloto sorteia o id do pedido dela: se a internet cair
// sem a tela saber se ela chegou, a segunda ida leva o mesmo id e é a mesma pergunta.
export const sortearPedido = () => window.crypto?.randomUUID?.() || null;
