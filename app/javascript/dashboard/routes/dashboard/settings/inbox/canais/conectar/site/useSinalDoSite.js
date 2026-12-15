// #3910 — o sinal do chat do site (#3687) enquanto a pessoa espera na jornada: uma consulta ao chegar e a cada 10 s com a
// aba à vista, por 15 minutos; depois, a cada minuto, porque a tela promete ficar verde sozinha e quem cuida do site pode
// colar o código mais tarde. Com a aba escondida, para; ao voltar para a aba, consulta na hora e ganha mais 15 minutos
// rápidos (ela pode ter ido abrir o site). Para de vez quando `chegou()` diz que o chat apareceu, e sai junto com a tela.
// A tela guardada pelo keep-alive das configurações (outra etapa na frente) também para, e volta quando reaparece.
// Cada consulta é um GET do canal, que só troca os três campos do sinal (`inboxes/atualizarSinalDoSite`).
import {
  getCurrentInstance,
  onActivated,
  onBeforeUnmount,
  onDeactivated,
  onMounted,
  watch,
} from 'vue';
import { useStore } from 'dashboard/composables/store';

export const INTERVALO_DO_SINAL = 10 * 1000;
export const JANELA_DO_SINAL = 15 * 60 * 1000;
export const INTERVALO_LENTO_DO_SINAL = 60 * 1000;

export const useSinalDoSite = (
  inboxId,
  { chegou = () => false, aoVoltar = () => {} } = {}
) => {
  const store = useStore();
  const instancia = getCurrentInstance();
  // Numa tela guardada pelo keep-alive (outra etapa na frente), nada consulta: a que monta ali dentro espera reaparecer.
  const naTela = () => {
    let atual = instancia;
    while (atual) {
      if (atual.isDeactivated) return false;
      atual = atual.parent;
    }
    return true;
  };
  let relogio = null;
  let lento = false;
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
    if (chegou() || !naTela()) {
      desligar();
      return;
    }
    consultar();
    if (!lento && Date.now() >= ate) {
      desligar();
      lento = true;
      relogio = setInterval(tique, INTERVALO_LENTO_DO_SINAL);
    }
  };
  const ligar = () => {
    ate = Date.now() + JANELA_DO_SINAL;
    if (lento) desligar();
    lento = false;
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

  // Entrar e sair valem uma vez cada: o onActivated roda logo depois do onMounted para a tela que monta junto com a
  // guardada, mas não para a que monta depois (o canal chegou da busca, depois de um F5).
  let dentro = false;
  const entrar = () => {
    if (dentro || !naTela()) return;
    dentro = true;
    document.addEventListener('visibilitychange', aoMudarDeAba);
    if (chegou()) return;
    consultar();
    if (document.visibilityState !== 'hidden') ligar();
  };
  const sair = () => {
    dentro = false;
    desligar();
    document.removeEventListener('visibilitychange', aoMudarDeAba);
  };
  // O canal pode chegar depois da tela (F5): quando deixa de estar "chegou", a consulta começa.
  watch(
    () => chegou(),
    agora => {
      if (agora || !dentro || relogio) return;
      if (document.visibilityState === 'hidden') return;
      consultar();
      ligar();
    }
  );
  onMounted(entrar);
  onActivated(entrar);
  onDeactivated(sair);
  onBeforeUnmount(sair);

  return { consultar };
};
