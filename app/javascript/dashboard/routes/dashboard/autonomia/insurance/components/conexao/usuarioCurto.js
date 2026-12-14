// O servidor devolve o usuário mascarado com um asterisco por letra escondida ("co***********@exemplo.com.br", ou
// "co*************" sem domínio). Na tela, a fileira de asteriscos parece dado censurado: ela vira três pontos e o
// resto fica ("co•••@exemplo.com.br").
export const usuarioCurto = hint => {
  if (!hint) return '';
  const inicio = hint.indexOf('*');
  if (inicio === -1) return hint;
  let fim = inicio;
  while (hint[fim] === '*') fim += 1;
  return `${hint.slice(0, inicio)}•••${hint.slice(fim)}`;
};
