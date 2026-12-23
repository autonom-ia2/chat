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

const topoDe = no => no?.getBoundingClientRect().top;

export const useRolagemDoGuia = recipiente => {
  let soltou = false;

  const ultimo = seletor =>
    [...(recipiente.value?.querySelectorAll(seletor) || [])].pop();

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
    const alvo = ultimo('[data-ao-vivo], [data-fala-do-guia]');
    if (!alvo) return;
    const topo = el.scrollTop + topoDe(alvo) - topoDe(el) - FOLGA_PX;
    el.scrollTop = Math.min(topo, el.scrollHeight - el.clientHeight);
  };

  // A pessoa já tinha escrito de novo: a resposta fica pronta acima da pergunta
  // nova, e a tela sobe junto com ela, para a leitura não sair do lugar.
  const manterResposta = async () => {
    const antes = topoDe(ultimo('[data-ao-vivo]'));
    await nextTick();
    const depois = topoDe(ultimo('[data-fala-do-guia]'));
    if (antes === undefined || depois === undefined) return;
    const el = recipiente.value;
    el.scrollTop += depois - antes;
    // A próxima resposta começa fora da vista: a pessoa ainda está nesta.
    const proxima = topoDe(ultimo('[data-ao-vivo]'));
    if (proxima >= topoDe(el) + el.clientHeight) soltou = true;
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
    manterResposta,
    pessoaRolou,
    pegouABarra,
    rolouPeloTeclado,
  };
};
