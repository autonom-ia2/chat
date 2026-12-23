// Abaixa a voz do Guia na hora em que a pessoa fala por cima (#4086). O modelo leva mais de 2 segundos para se calar;
// o navegador percebe a fala dela em cerca de um décimo de segundo.
//
// Não ouve palavras, só o volume dos dois lados, a cada quadro. "Aham" abaixa por um instante e o Guia continua;
// quem corta de verdade não ouve o resto da frase antiga, e a resposta nova já chega no volume normal.
export const VOLUME_BAIXO = 0.12;

const MINIMO = 0.012; // abaixo disto é silêncio de microfone
const ACIMA_DO_RUIDO = 4; // quantas vezes acima do ruído da sala
const ECO = 0.25; // sobra da voz do Guia que volta pelo microfone
const QUADROS_PARA_FALA = 5;
const FIM_DA_FALA_MS = 400;
const FALA_CURTA_MS = 700; // "aham", "certo"
const ESPERA_CURTA_MS = 900;
const ESPERA_LONGA_MS = 3000;
const MESMA_FALA_MS = 1500; // "espera… para um pouquinho" é uma fala só
const PAUSA_DO_GUIA_MS = 400;
const VOZ_DO_GUIA = 0.006;

export const criarAbaixador = ({ aoMudar }) => {
  let ruido = MINIMO / ACIMA_DO_RUIDO;
  let seguidos = 0;
  let comecou = null;
  let ultimaDela = -Infinity;
  let ultimaDoGuia = -Infinity;
  let baixo = false;
  let cedeu = false; // já se calou depois que ela começou: o que vier agora é a resposta

  const mudar = novo => {
    if (baixo === novo) return;
    baixo = novo;
    aoMudar(novo ? VOLUME_BAIXO : 1);
  };

  const podeVoltar = agora => {
    const calada = agora - ultimaDela;
    if (calada < FIM_DA_FALA_MS) return false;
    if (agora - ultimaDoGuia >= PAUSA_DO_GUIA_MS) return true;
    const curta = cedeu || ultimaDela - comecou < FALA_CURTA_MS;
    return calada >= (curta ? ESPERA_CURTA_MS : ESPERA_LONGA_MS);
  };

  // `microfone` e `guia`: volume médio (RMS) do quadro. `guia` é o som que chega, antes de abaixar.
  const quadro = (agora, microfone, guia) => {
    if (guia > VOZ_DO_GUIA) ultimaDoGuia = agora;
    else if (agora - ultimaDoGuia >= PAUSA_DO_GUIA_MS) cedeu = true;
    const limiar = Math.max(MINIMO, ruido * ACIMA_DO_RUIDO, guia * ECO);
    const alto = microfone > limiar;
    seguidos = alto ? seguidos + 1 : 0;
    // O ruído da sala sobe devagar e desce depressa: a fala dela não vira "ruído".
    if (!alto) ruido += (microfone - ruido) * (microfone < ruido ? 0.2 : 0.02);

    if (seguidos >= QUADROS_PARA_FALA) {
      if (agora - ultimaDela > MESMA_FALA_MS) {
        comecou = agora;
        cedeu = false;
      }
      ultimaDela = agora;
      if (agora - ultimaDoGuia < PAUSA_DO_GUIA_MS) mudar(true);
    } else if (baixo && podeVoltar(agora)) mudar(false);
  };

  return { quadro, soltar: () => mudar(false) };
};
