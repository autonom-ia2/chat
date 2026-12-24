import { soDigitos } from '../fonte/texto';

const TAMANHO = 11;

// "12345678" -> "123.456.78", enquanto a pessoa digita ou cola.
export const cpfEnquantoDigita = valor => {
  const d = soDigitos(valor).slice(0, TAMANHO);
  const comPontos = [d.slice(0, 3), d.slice(3, 6), d.slice(6, 9)]
    .filter(Boolean)
    .join('.');
  return d.length > 9 ? `${comPontos}-${d.slice(9)}` : comPontos;
};
