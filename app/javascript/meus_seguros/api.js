// Mesma origem, sem login. O segredo do link vai no corpo, nunca no endereço.
export class Falha extends Error {
  constructor(status, dados) {
    super(`http_${status}`);
    this.status = status;
    this.dados = dados || {};
  }
}

const pedir = async (caminho, corpo) => {
  let resposta;
  try {
    resposta = await fetch(`/meus-seguros/${caminho}`, {
      method: 'POST',
      headers: {
        Accept: 'application/json',
        'Content-Type': 'application/json',
      },
      credentials: 'same-origin',
      cache: 'no-store',
      body: JSON.stringify(corpo),
    });
  } catch {
    throw new Falha(0);
  }
  const dados = await resposta.json().catch(() => null);
  if (!resposta.ok) throw new Falha(resposta.status, dados);
  return dados;
};

const trecho = publico => encodeURIComponent(publico);

export const abrir = (publico, segredo, resposta) =>
  pedir(`${trecho(publico)}/abrir`, { segredo, ...(resposta && { resposta }) });

export const pedirLinkNovo = (publico, segredo) =>
  pedir(`${trecho(publico)}/link_novo`, { segredo });

export const enderecoDoPdf = (publico, id) =>
  `/meus-seguros/${trecho(publico)}/pdf/${encodeURIComponent(id)}`;
