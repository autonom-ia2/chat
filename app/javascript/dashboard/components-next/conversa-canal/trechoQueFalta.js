// #3359: o link da busca deixa um trecho por buscar depois da mensagem `lacunaApos`. Busca-se quando ela está na tela ou a
// uma tela de aparecer. A escondida não tem linha na lista: vale a anterior que aparece.
export const pertoDoTrechoQueFalta = (painel, { messages, lacunaApos }) => {
  const ate = messages.findIndex(({ id }) => id === lacunaApos);
  const visivel = messages
    .slice(0, ate + 1)
    .findLast(({ id }) => document.getElementById(`message${id}`));
  if (!visivel) return false;

  const linha = document
    .getElementById(`message${visivel.id}`)
    .getBoundingClientRect();
  const tela = painel.getBoundingClientRect();
  return (
    linha.top < tela.bottom + painel.clientHeight && linha.bottom > tela.top
  );
};
