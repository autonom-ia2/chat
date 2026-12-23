// Cuidar dos comentários (#4059): a chamada ao servidor que não volta nem falha (a conexão ficou pendurada) deixaria o botão girando sem
// fim. O servidor corta a dele em 15 s; passado o dobro, ela conta como a rede que caiu: um erro sem `response`, que a tela já trata.
export const PRAZO_DA_CHAMADA_MS = 30000;

export const comPrazo = chamada => {
  let relogio;
  const prazo = new Promise((_, falhar) => {
    relogio = setTimeout(
      () => falhar(new Error('sem resposta no prazo')),
      PRAZO_DA_CHAMADA_MS
    );
  });
  return Promise.race([chamada, prazo]).finally(() => clearTimeout(relogio));
};
