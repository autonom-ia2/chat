import { nextTick, onBeforeUnmount, onMounted, watch } from 'vue';

export const FUNDO = '[data-fundo-da-gaveta]';

// #3856: com a gaveta do menu aberta no celular, a página ao lado dela no layout (o `[data-fundo-da-gaveta]` do
// Dashboard.vue) fica `inert`. O leitor de tela, que anda pelo cursor virtual e não pelo Tab, deixa de ler e tocar a
// tela de fundo. Não é o <main> inteiro: a ligação que chega e as janelas que a própria gaveta abre (criar conta,
// atalhos, aparência) moram nele e precisam atender ao toque. Gaveta fechada ou computador: nada fica `inert`.
//
// `gaveta`: ref do <aside>. `modal`: computed, true enquanto a gaveta está aberta como janela.
export const useFundoInerte = (gaveta, modal) => {
  // Só os que nós marcamos: um fundo que já estava `inert` por outro motivo continua como estava.
  let marcados = [];

  const soltar = () => {
    marcados.forEach(el => el.removeAttribute('inert'));
    marcados = [];
  };

  const prender = () => {
    const layout = gaveta.value?.parentElement;
    if (!layout) return;
    marcados = [...layout.querySelectorAll(FUNDO)].filter(
      el => !el.hasAttribute('inert')
    );
    marcados.forEach(el => el.setAttribute('inert', ''));
  };

  // Fechar solta na hora (`flush: 'sync'`): o ForkSidebarNav devolve o foco ao botão que abriu, e ele mora no fundo;
  // ainda `inert`, o foco não volta. Abrir prende depois da renderização: o ForkSidebarNav guarda antes quem abriu
  // (`document.activeElement`), e o que fica `inert` com o foco perde o foco.
  const aplicar = ligado => {
    if (!ligado) {
      soltar();
      return;
    }
    nextTick(() => {
      if (modal.value && !marcados.length) prender();
    });
  };

  watch(modal, aplicar, { flush: 'sync' });
  onMounted(() => aplicar(modal.value));
  onBeforeUnmount(soltar);
};
