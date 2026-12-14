// A conversa cresce sem ninguém rolar (#3366): a foto e o vídeo só ganham altura depois de carregar. Quem está no fim
// continua no fim. Quem foi levado à faixa de não lidas continua nela. Quem subiu, abriu um "Ler mais" ou foi levado a
// uma citação fica onde está.
import { pertoDoFim } from './rolagemDaPele';

const NO_FIM = 40;
const GESTOS = ['wheel', 'touchstart', 'pointerdown', 'keydown'];
const CARREGOU = ['load', 'loadedmetadata'];

export const seguirMidia = (painel, descer) => {
  let noFim = true;
  // A tela levou a conversa até ali: a rolagem dela não conta como escolha da pessoa, a não ser sair do fim.
  let guiada = false;
  let voltarAoLugar = null;
  let topo = painel.scrollTop;
  let altura = painel.scrollHeight;
  const controle = new AbortController();

  const aoRolar = () => {
    const antes = topo;
    const alturaAntes = altura;
    topo = painel.scrollTop;
    altura = painel.scrollHeight;
    const subiu = topo < antes;
    // Uma foto menor que o lugar dela faz o navegador recuar sozinho: só é a pessoa se a altura é a mesma.
    const pessoaSubiu = noFim && subiu && altura === alturaAntes;
    if (topo === antes || (guiada && !pessoaSubiu)) return;
    // A conversa aberta na faixa pode caber inteira: ali a pessoa também está no fim.
    const estavaNoFim = noFim || voltarAoLugar !== null;
    guiada = false;
    voltarAoLugar = null;
    noFim = subiu
      ? estavaNoFim && pertoDoFim(painel, 1)
      : pertoDoFim(painel, NO_FIM);
  };
  const aoMexer = () => {
    guiada = false;
  };
  // O clique pode abrir um texto longo, que cresce para baixo sem rolar: ali a pessoa deixou de estar no fim, ou na faixa.
  const aoClicar = () => {
    const alturaAntes = painel.scrollHeight;
    requestAnimationFrame(() => {
      if (guiada) return;
      noFim = noFim && pertoDoFim(painel, NO_FIM);
      if (painel.scrollHeight !== alturaAntes) voltarAoLugar = null;
    });
  };
  // O balão toma o tamanho da mídia logo depois do aviso dela: ajusta no quadro seguinte.
  const aoCarregar = () =>
    requestAnimationFrame(() => {
      if (controle.signal.aborted) return;
      if (noFim) descer();
      else voltarAoLugar?.();
    });

  const ouvir = (aviso, funcao, opcoes) =>
    painel.addEventListener(aviso, funcao, {
      signal: controle.signal,
      ...opcoes,
    });
  ouvir('scroll', aoRolar);
  ouvir('click', aoClicar, { capture: true });
  GESTOS.forEach(gesto => ouvir(gesto, aoMexer, { passive: true }));
  // O aviso da mídia não sobe até o painel: só passa por ele na descida.
  CARREGOU.forEach(aviso => ouvir(aviso, aoCarregar, { capture: true }));

  const marcar = (chegouAoFim, voltar = null) => {
    noFim = chegouAoFim;
    guiada = true;
    voltarAoLugar = voltar;
    topo = painel.scrollTop;
    altura = painel.scrollHeight;
  };

  return {
    estaNoFim: () => noFim,
    // Aberta na faixa, sem a pessoa ter mexido, e com a última mensagem à vista.
    naFaixaENoFim: () => voltarAoLugar !== null && pertoDoFim(painel, NO_FIM),
    foiAteAFaixa: () => voltarAoLugar !== null,
    chegouAoFim: () => marcar(true),
    // `voltar` põe a conversa de novo no lugar quando a mídia muda a altura dela.
    foiLevada: voltar => marcar(false, voltar),
    parar: () => controle.abort(),
  };
};
