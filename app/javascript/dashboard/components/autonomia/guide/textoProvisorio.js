// #4083 — o texto que ainda está sendo escrito, pronto para a tela: a pessoa
// nunca vê o símbolo de um negrito, link ou lista pela metade. Sem regex: só
// `split`, `lastIndexOf` e `slice`.
const quantos = (texto, marca) => texto.split(marca).length - 1;

const fechar = (texto, marca) => {
  if (quantos(texto, marca) % 2 === 0) return texto;
  // Com espaço antes da marca, ela não fecha: apareceria na tela.
  return texto.endsWith(marca)
    ? texto.slice(0, -marca.length).trimEnd()
    : `${texto}${marca}`;
};

// `[texto](endereço` ou `[grafico:1`: espera fechar.
const semLinkAberto = texto => {
  const abre = texto.lastIndexOf('[');
  if (abre < 0) return texto;
  const fecha = texto.indexOf(']', abre);
  if (fecha < 0) return texto.slice(0, abre);
  const ehLink = texto[fecha + 1] === '(';
  return ehLink && texto.indexOf(')', fecha) < 0 ? texto.slice(0, abre) : texto;
};

// A última linha só com o sinal da lista ou do título ("-", "2.", "##") ainda
// não diz nada, e "-" sozinho viraria um título.
const SINAIS = '-=*#+>.0123456789 ';
const semSinalSolto = texto => {
  const inicio = texto.lastIndexOf('\n') + 1;
  if (!inicio) return texto;
  const soSinais = [...texto.slice(inicio)].every(c => SINAIS.includes(c));
  return soSinais ? texto.slice(0, inicio).trimEnd() : texto;
};

export const textoProvisorio = texto => {
  const limpo = semSinalSolto(semLinkAberto(String(texto || '')).trimEnd());
  // Um `*` solto no fim pode ser a metade de um `**`.
  const semMetade =
    limpo.endsWith('*') && !limpo.endsWith('**')
      ? limpo.slice(0, -1).trimEnd()
      : limpo;
  return fechar(fechar(semMetade, '**'), '`');
};
