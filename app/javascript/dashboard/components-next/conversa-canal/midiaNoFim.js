// A foto, o vídeo e a figurinha só ganham altura depois de carregar, quando a conversa já rolou até eles (#3366). Com a
// conversa no fim, `aoCrescer` é chamado para descer de novo. Quem subiu, e quem foi levado a uma mensagem ou à faixa de
// não lidas, fica onde está.
import { pertoDoFim } from './rolagemDaPele';

const NO_FIM = 40;
const GESTOS = ['wheel', 'touchstart', 'pointerdown', 'keydown'];
const CARREGOU = ['load', 'loadedmetadata'];

export const seguirMidia = (painel, aoCrescer) => {
  let noFim = true;
  let levada = false;
  let topo = painel.scrollTop;

  const aoRolar = () => {
    const antes = topo;
    topo = painel.scrollTop;
    // Mesma posição: é o aviso da rolagem já marcada, que chega depois, às vezes com a mídia já alta.
    if (levada || topo === antes) return;
    noFim =
      topo < antes
        ? noFim && pertoDoFim(painel, 1)
        : pertoDoFim(painel, NO_FIM);
  };
  // Levada a um lugar, a conversa só volta a acompanhar o fim quando a própria pessoa rola.
  const aoMexer = () => {
    levada = false;
  };
  // O balão toma o tamanho da mídia logo depois deste aviso: mede no quadro seguinte.
  const aoCarregar = () => {
    if (noFim) requestAnimationFrame(aoCrescer);
  };

  painel.addEventListener('scroll', aoRolar);
  GESTOS.forEach(gesto =>
    painel.addEventListener(gesto, aoMexer, { passive: true })
  );
  // O aviso da mídia não sobe até o painel: só chega a ele na descida.
  CARREGOU.forEach(aviso => painel.addEventListener(aviso, aoCarregar, true));

  return {
    marcar(chegouAoFim) {
      noFim = chegouAoFim;
      levada = !chegouAoFim;
      topo = painel.scrollTop;
    },
    parar() {
      painel.removeEventListener('scroll', aoRolar);
      GESTOS.forEach(gesto => painel.removeEventListener(gesto, aoMexer));
      CARREGOU.forEach(aviso =>
        painel.removeEventListener(aviso, aoCarregar, true)
      );
    },
  };
};
