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
    const el = recipiente.value;
    const foraDaVista = topo => topo >= topoDe(el) + el.clientHeight;
    const antes = topoDe(ultimo('[data-ao-vivo]'));
    // Quem voltou para ler o começo da conversa não sai de lá.
    if (antes === undefined || foraDaVista(antes)) return;
    await nextTick();
    el.scrollTop += topoDe(ultimo('[data-fala-do-guia]')) - antes;
    // A próxima resposta começa fora da vista: a pessoa ainda está nesta.
    if (foraDaVista(topoDe(ultimo('[data-ao-vivo]')))) soltou = true;
  };

  // #4085 — a próxima ação da fila entra logo abaixo da que a pessoa respondeu. Ela
  // vem inteira à vista, também para quem tinha rolado, e a tela anda só o preciso:
  // o desfecho da anterior continua logo acima. A que não cabe mostra os botões, e o
  // que vai mudar fica preso no topo do cartão.
  const mostrarFala = async id => {
    soltou = false;
    await nextTick();
    const el = recipiente.value;
    const alvo = ultimo(`[data-fala="${id}"]`);
    if (!alvo) return;
    const { top, bottom } = alvo.getBoundingClientRect();
    const doTopo = el.scrollTop - topoDe(el);
    const peloComeco = doTopo + top - FOLGA_PX;
    const peloFim = doTopo + bottom + FOLGA_PX - el.clientHeight;
    el.scrollTop = Math.max(peloFim, Math.min(peloComeco, el.scrollTop));
  };

  // #4253 — o cartão em que a pessoa trabalha agora (o QR Code do WhatsApp) mudou de
  // tamanho: ele fica inteiro à vista, menos para quem rolou.
  const mostrarCartao = async id => {
    if (!soltou) await mostrarFala(id);
  };

  // A que se lê de cima para baixo, sem nada a decidir.
  const mostrarDoComeco = async id => {
    soltou = false;
    await nextTick();
    const el = recipiente.value;
    const alvo = ultimo(`[data-fala="${id}"]`);
    if (alvo) el.scrollTop += topoDe(alvo) - topoDe(el) - FOLGA_PX;
  };

  // A resposta com uma ação para confirmar: os botões à vista, menos para quem rolou.
  const mostrarDecisao = async () => {
    if (!soltou) await aoFim();
  };

  // A pessoa está seguindo os passos de uma resposta: a tela não sai deles até a
  // próxima pergunta, mesmo que a conversa ainda caiba inteira (#4084).
  const ficarAqui = () => {
    soltou = true;
  };

  // Uma mensagem não foi enviada e desceu para o fim. Quem estava no fim a vê, e a
  // tela fica parada ali: a resposta que ainda cresce não a leva de volta ao começo.
  // Quem lia mais acima não sai do lugar.
  const mostrarFalha = async () => {
    const el = recipiente.value;
    if (!el) return;
    const falta = el.scrollHeight - el.scrollTop - el.clientHeight;
    if (falta > FOLGA_PX) return;
    await aoFim();
    soltou = true;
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
    mostrarFala,
    mostrarCartao,
    mostrarDoComeco,
    mostrarDecisao,
    ficarAqui,
    mostrarFalha,
    pessoaRolou,
    pegouABarra,
    rolouPeloTeclado,
  };
};
