// Sem acento e sem maiúscula, para "horario" achar "Horários". Comparação por `includes`, sem regex.
const LETRA_COM_ACENTO_DE = 0x300;
const LETRA_COM_ACENTO_ATE = 0x36f;
export const normalizar = texto =>
  [...(texto || '').normalize('NFD').toLocaleLowerCase('pt-BR')]
    .filter(letra => {
      const codigo = letra.charCodeAt(0);
      return codigo < LETRA_COM_ACENTO_DE || codigo > LETRA_COM_ACENTO_ATE;
    })
    .join('')
    .trim();
