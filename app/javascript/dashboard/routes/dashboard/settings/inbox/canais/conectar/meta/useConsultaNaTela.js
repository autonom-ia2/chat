// #3911 — consultar de tempos em tempos enquanto a pessoa olha a tela, uma consulta de cada vez: a resposta de uma nunca
// chega depois da seguinte. Consulta ao chegar e, a cada resposta, marca a próxima pelo `intervalo(tempo olhando)`. Com a
// aba escondida, para (menos a primeira, o ponto de partida); ao voltar, consulta na hora e o tempo recomeça. As
// configurações guardam as telas abertas (keep-alive), e cada uma guardada também monta a etapa atual: só a que está na
// tela consulta. Quando `vale()` diz não, para. A consulta recebe `naTela()`, para saber se a pessoa saiu enquanto a
// resposta vinha.
import {
  getCurrentInstance,
  onActivated,
  onBeforeUnmount,
  onDeactivated,
  onMounted,
} from 'vue';

export const useConsultaNaTela = (
  consultar,
  { intervalo, vale = () => true }
) => {
  const instancia = getCurrentInstance();
  // O Vue pode reativar a tela guardada depois de desmontar a etapa de dentro: quem saiu não volta a consultar.
  let saiuDeVez = false;
  const naTela = () => {
    if (saiuDeVez) return false;
    let atual = instancia;
    while (atual) {
      if (atual.isDeactivated) return false;
      atual = atual.parent;
    }
    return true;
  };

  let relogio = null;
  let desde = 0;
  let emVoo = false;
  let dentro = false;
  let primeira = true;
  const podeConsultar = () =>
    naTela() && (primeira || document.visibilityState !== 'hidden') && vale();

  const rodada = async () => {
    clearTimeout(relogio);
    if (emVoo || !podeConsultar()) return;
    emVoo = true;
    primeira = false;
    try {
      await consultar({ naTela });
    } catch {
      // A próxima rodada tenta de novo.
    }
    emVoo = false;
    if (podeConsultar())
      relogio = setTimeout(rodada, intervalo(Date.now() - desde));
  };
  const aoMudarDeAba = () => {
    desde = Date.now();
    rodada();
  };

  // O onActivated roda logo depois do onMounted na tela que monta à vista: entrar vale uma vez só.
  const entrar = () => {
    if (dentro || !naTela()) return;
    dentro = true;
    document.addEventListener('visibilitychange', aoMudarDeAba);
    aoMudarDeAba();
  };
  const sair = () => {
    dentro = false;
    clearTimeout(relogio);
    document.removeEventListener('visibilitychange', aoMudarDeAba);
  };
  onMounted(entrar);
  onActivated(entrar);
  onDeactivated(sair);
  onBeforeUnmount(() => {
    saiuDeVez = true;
    sair();
  });
};
