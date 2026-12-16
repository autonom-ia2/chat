// #3930 — o servidor abre a página do site e diz se o código do chat está lá. A tela pede quando o chat não apareceu e
// consulta a cada 2 s, por no máximo 30 s. Deu errado, demorou ou passou do limite de pedidos: `estado` volta a ser vazio
// e a tela fica com o texto de sempre, sem mostrar erro. O sinal do navegador (#3687) continua valendo mais.
import { onBeforeUnmount, ref } from 'vue';
import InboxesAPI from 'dashboard/api/inboxes';

export const INTERVALO_DA_CONFERENCIA = 2 * 1000;
export const PRAZO_DA_CONFERENCIA = 30 * 1000;

const CONFERINDO = 'conferindo';
const RESULTADOS = [
  'codigo_na_pagina',
  'codigo_de_outro_canal',
  'nao_achamos',
  'nao_abriu',
];

export const useConferenciaDoSite = inboxId => {
  // '' (nada a dizer), 'conferindo' ou um dos quatro resultados.
  const estado = ref('');
  let relogio = null;
  let prazo = null;
  // Cada conferência tem a sua vez: a resposta de uma que já parou não muda a tela.
  let vez = 0;

  const terminar = resultado => {
    vez += 1;
    clearTimeout(relogio);
    clearTimeout(prazo);
    estado.value = resultado;
  };
  const parar = () => terminar('');

  const perguntar = async pergunta => {
    const minha = vez;
    let resposta = '';
    try {
      const { data } = await pergunta();
      resposta = data.estado;
    } catch {
      // Sem resposta, a tela fica com o texto de sempre.
    }
    if (minha !== vez) return;
    if (resposta === CONFERINDO) {
      relogio = setTimeout(
        () => perguntar(() => InboxesAPI.conferenciaDoSite(inboxId())),
        INTERVALO_DA_CONFERENCIA
      );
      return;
    }
    terminar(RESULTADOS.includes(resposta) ? resposta : '');
  };

  const conferir = () => {
    terminar(CONFERINDO);
    // Vale também para uma resposta que nunca chega.
    prazo = setTimeout(parar, PRAZO_DA_CONFERENCIA);
    return perguntar(() => InboxesAPI.conferirSite(inboxId()));
  };

  onBeforeUnmount(parar);

  return { estado, conferir, parar };
};
