import { nextTick } from 'vue';

// #4083 — a rolagem da conversa. A resposta nova é mostrada pelo começo: a tela
// desce com ela até o começo encostar no topo, e aí para, para a pessoa ler. Se a
// pessoa rolar, a tela não puxa mais até a próxima pergunta.
const FOLGA_PX = 16;
const TECLAS_DE_ROLAR = [
  'ArrowUp',
  'ArrowDown',
  'PageUp',
  'PageDown',
  'Home',
  'End',
  ' ',
];

export const useRolagemDoGuia = recipiente => {
  let soltou = false;

  const aoFim = async () => {
    soltou = false;
    await nextTick();
    const el = recipiente.value;
    if (el) el.scrollTop = el.scrollHeight;
  };

  const acompanharResposta = async () => {
    if (soltou) return;
    await nextTick();
    const el = recipiente.value;
    const alvo = [
      ...(el?.querySelectorAll('[data-ao-vivo], [data-fala-do-guia]') || []),
    ].pop();
    if (!alvo) return;
    const topo =
      el.scrollTop +
      alvo.getBoundingClientRect().top -
      el.getBoundingClientRect().top -
      FOLGA_PX;
    el.scrollTop = Math.min(topo, el.scrollHeight - el.clientHeight);
  };

  const pessoaRolou = () => {
    const el = recipiente.value;
    if (el && el.scrollHeight > el.clientHeight) soltou = true;
  };

  // Só a barra de rolagem: tocar no espaço vazio não é rolar.
  const pegouABarra = ({ offsetX }) => {
    if (offsetX < 0 || offsetX >= recipiente.value.clientWidth) pessoaRolou();
  };

  const rolouPeloTeclado = ({ key }) => {
    if (TECLAS_DE_ROLAR.includes(key)) pessoaRolou();
  };

  return {
    aoFim,
    acompanharResposta,
    pessoaRolou,
    pegouABarra,
    rolouPeloTeclado,
  };
};
