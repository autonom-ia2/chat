import { onBeforeUnmount, watch, watchPostEffect } from 'vue';

export const FUNDO = '[data-fundo-da-gaveta]';

// #3856: com a gaveta do menu aberta no celular, a página ao lado dela no layout (o `[data-fundo-da-gaveta]` do
// Dashboard.vue) fica `inert`. O leitor de tela, que anda pelo cursor virtual e não pelo Tab, deixa de ler e tocar a
// tela de fundo. Não é o <main> inteiro: a ligação que chega e as janelas que a própria gaveta abre (criar conta,
// atalhos, aparência) moram nele, e a gaveta fecha quando elas aparecem (Sidebar.vue, Dashboard.vue). Gaveta fechada
// ou computador: o fundo não fica `inert`.
//
// `gaveta`: ref do <aside>. `modal`: computed, true enquanto a gaveta está aberta como janela.
export const useFundoInerte = (gaveta, modal) => {
  let marcados = [];

  const soltar = () => {
    marcados.forEach(el => el.removeAttribute('inert'));
    marcados = [];
  };

  const prender = () => {
    marcados = [...gaveta.value.parentElement.querySelectorAll(FUNDO)];
    marcados.forEach(el => el.setAttribute('inert', ''));
  };

  // Fechar solta na hora (`flush: 'sync'`): o ForkSidebarNav devolve o foco ao botão que abriu, e ele mora no fundo;
  // ainda `inert`, o foco não volta. Abrir prende depois da renderização (efeito `post`, que também roda ao montar):
  // o ForkSidebarNav guarda antes quem abriu (`document.activeElement`), e o que fica `inert` com o foco perde o foco.
  // É efeito, não `watch`: fechar e reabrir no mesmo instante ainda prende de novo.
  watch(
    modal,
    ligado => {
      if (!ligado) soltar();
    },
    { flush: 'sync' }
  );
  watchPostEffect(() => {
    if (modal.value && !marcados.length) prender();
  });
  onBeforeUnmount(soltar);
};
