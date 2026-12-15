// #3910 — o sinal do chat do site (#3687) enquanto a pessoa espera na jornada: uma consulta ao chegar e a cada 10 s com a
// aba à vista, por até 15 minutos. Com a aba escondida, para; ao voltar para a aba, consulta na hora e ganha mais 15
// minutos (ela pode ter ido abrir o site). Para de vez quando `chegou()` diz que o chat apareceu, e sai junto com a tela.
// Cada consulta é um GET do canal, que só troca os três campos do sinal (`inboxes/atualizarSinalDoSite`).
import { onBeforeUnmount, onMounted } from 'vue';
import { useStore } from 'dashboard/composables/store';

export const INTERVALO_DO_SINAL = 10 * 1000;
export const JANELA_DO_SINAL = 15 * 60 * 1000;

export const useSinalDoSite = (
  inboxId,
  { chegou = () => false, aoVoltar = () => {} } = {}
) => {
  const store = useStore();
  let relogio = null;
  let ate = 0;

  const consultar = () =>
    store
      .dispatch('inboxes/atualizarSinalDoSite', Number(inboxId()))
      .catch(() => {});
  const desligar = () => {
    clearInterval(relogio);
    relogio = null;
  };
  const tique = () => {
    if (chegou() || Date.now() >= ate) {
      desligar();
      return;
    }
    consultar();
  };
  const ligar = () => {
    ate = Date.now() + JANELA_DO_SINAL;
    if (!relogio) relogio = setInterval(tique, INTERVALO_DO_SINAL);
  };

  const aoMudarDeAba = () => {
    if (document.visibilityState === 'hidden') {
      desligar();
      return;
    }
    if (chegou()) return;
    consultar();
    ligar();
    aoVoltar();
  };

  onMounted(() => {
    document.addEventListener('visibilitychange', aoMudarDeAba);
    if (chegou()) return;
    consultar();
    if (document.visibilityState !== 'hidden') ligar();
  });
  onBeforeUnmount(() => {
    desligar();
    document.removeEventListener('visibilitychange', aoMudarDeAba);
  });

  return { consultar };
};
