// Quanto tempo a pessoa leva para ler, em ms: três palavras por segundo.
export const tempoDeLeitura = texto =>
  (String(texto || '')
    .replaceAll('\n', ' ')
    .split(' ')
    .filter(Boolean).length /
    3) *
  1000;
