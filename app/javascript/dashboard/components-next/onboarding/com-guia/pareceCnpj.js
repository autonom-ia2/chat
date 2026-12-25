const TAMANHO = 14;
// Ditado algarismo por algarismo.
const PEDACOS = 14;
// O maior pedaço entre os sinais ("01DE"). Palavra maior e sem algarismo
// ("barra", "traço") não é do número.
const MAIOR_PEDACO = 4;

const algarismo = c => c >= '0' && c <= '9';
const letras = texto =>
  [...texto].filter(c => c.toLowerCase() !== c.toUpperCase()).length;
const sinaisDe = texto =>
  [...texto.toUpperCase()].filter(c => algarismo(c) || (c >= 'A' && c <= 'Z'));
const comLetras = sinais =>
  sinais.length === TAMANHO && sinais.slice(-2).every(algarismo);

// Módulo 11, com o valor de cada caractere (código menos 48).
const digito = sinais => {
  const soma = [...sinais]
    .reverse()
    .reduce((total, c, i) => total + (c.charCodeAt(0) - 48) * (2 + (i % 8)), 0);
  const resto = soma % 11;
  return String(resto < 2 ? 0 : 11 - resto);
};
const confere = sinais =>
  comLetras(sinais) &&
  digito(sinais.slice(0, 12)) === sinais[12] &&
  digito(sinais.slice(0, 13)) === sinais[13];

// A pessoa mandou um CNPJ? Também com um ou dois algarismos a menos, com letras
// (o formato novo) ou ditado aos pedaços. O servidor lê do mesmo jeito.
export const pareceCnpj = (texto = '') => {
  if ([...texto].filter(algarismo).length >= 12) return true;
  const palavras = texto
    .split(' ')
    .filter(p => [...p].some(algarismo) || letras(p) <= MAIOR_PEDACO)
    .map(sinaisDe)
    .filter(sinais => sinais.length);
  return palavras.some(
    (palavra, i) =>
      comLetras(palavra) ||
      palavras
        .slice(i, i + PEDACOS)
        .some((_, fim) => confere(palavras.slice(i, i + fim + 1).flat()))
  );
};
