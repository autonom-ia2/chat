// #4066 — soltar um arquivo em qualquer ponto da tela enquanto a gaveta está aberta. `ativo` (função) diz quando vale;
// `arrastando` acende o realce. Quem já tratou o arquivo (a área de soltar, SoltarPdf) fica com ele: aqui só passa o que sobrou.
import { ref } from 'vue';
import { useEventListener } from '@vueuse/core';

export const useSoltarNaGaveta = ({ ativo, aoSoltar }) => {
  const arrastando = ref(false);
  const vale = evento =>
    !evento.defaultPrevented &&
    ativo() &&
    [...(evento.dataTransfer?.types || [])].includes('Files');

  useEventListener(window, 'dragover', evento => {
    arrastando.value = vale(evento);
    if (arrastando.value) evento.preventDefault();
  });
  // Sem `relatedTarget`, o arquivo saiu da janela.
  useEventListener(window, 'dragleave', evento => {
    if (!evento.relatedTarget) arrastando.value = false;
  });
  useEventListener(window, 'drop', evento => {
    arrastando.value = false;
    if (!vale(evento)) return;
    evento.preventDefault();
    const [arquivo] = evento.dataTransfer.files;
    if (arquivo) aoSoltar(arquivo);
  });

  return { arrastando };
};
