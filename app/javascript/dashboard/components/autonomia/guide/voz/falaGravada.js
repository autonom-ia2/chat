// As falas fixas do Guia, na mesma voz da conversa (#4086). Conectar leva alguns segundos: gravadas, elas saem na hora
// do toque, e a pessoa nunca fala com o silêncio.
const FALAS = { OI: 'oi', PERMITIR: 'permitir', VOLTEI: 'voltei' };
const IDIOMAS = ['pt', 'en'];

const tocador = new Audio();

export const calarGravada = () => tocador.pause();

// Resolve quando a fala termina, ou logo, quando não há gravação no idioma dela ou o navegador não toca.
export const falarGravada = (fala, locale) =>
  new Promise(terminou => {
    const idioma = locale.split('_')[0];
    if (!IDIOMAS.includes(idioma)) {
      terminou();
      return;
    }
    tocador.onended = terminou;
    tocador.onpause = terminou;
    tocador.onerror = terminou;
    tocador.src = `/audio/dashboard/guia/${fala}-${idioma}.mp3`;
    tocador.play().catch(terminou);
  });

export { FALAS };
