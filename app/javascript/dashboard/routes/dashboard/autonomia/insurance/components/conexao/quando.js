// #3703 — quando algo aconteceu, do jeito que a pessoa fala: "hoje às 12h00" ou "01/12 às 10h35". Instante absoluto,
// nunca "há 3 minutos": a pessoa confere contra o que viu no Aggilizador, e o texto não envelhece sozinho na tela.
// `t` é o do vue-i18n; as frases ficam em INSURANCE.CONEXAO_NOVA.QUANDO.
const NS = 'INSURANCE.CONEXAO_NOVA.QUANDO';

const doisDigitos = n => String(n).padStart(2, '0');

export const quando = (t, iso, agora = new Date()) => {
  if (!iso) return '';
  const data = new Date(iso);
  if (Number.isNaN(data.getTime())) return '';
  const hora = t(`${NS}.HORA`, {
    h: doisDigitos(data.getHours()),
    m: doisDigitos(data.getMinutes()),
  });
  if (data.toDateString() === agora.toDateString()) {
    return t(`${NS}.HOJE`, { hora });
  }
  return t(`${NS}.DIA`, {
    d: doisDigitos(data.getDate()),
    mes: doisDigitos(data.getMonth() + 1),
    hora,
  });
};
