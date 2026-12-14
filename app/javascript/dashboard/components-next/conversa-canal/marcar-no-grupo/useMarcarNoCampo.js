// O @ do campo de escrever abre as pessoas do grupo (#3329). O Editor.vue só liga estas peças às dele.
// - `grupo()`: o de useMarcarNoGrupo, ou null;
// - `editor()`: o EditorView; `gatilho`: onde está o @ digitado; `aberta` e `termo`: a lista do @ e a busca;
// - `privada()`: na nota, o @ continua sendo da equipe.
import { computed, ref } from 'vue';
import { corNoCampo, marcacaoNoCursor } from './corNoCampo';

export const useMarcarNoCampo = ({
  grupo,
  editor,
  gatilho,
  aberta,
  termo,
  privada,
}) => {
  // Só o @ que acabou de ser digitado abre a lista, com o cursor logo depois dele. Um @palavra que já estava no texto
  // (rascunho reaberto, espaço apagado) e um nome já marcado não abrem.
  const arrobaNova = ref(false);
  const rotulos = () => (privada() ? [] : grupo()?.rotulos() || []);

  const mostrarPessoas = computed(
    () => aberta.value && !privada() && Boolean(grupo()) && arrobaNova.value
  );

  // A lista não abriu, ou foi fechada, e o @ ficou no campo: outro @ logo depois dele tenta de novo, em vez de virar "@@".
  const reabrir = (view, de, ate, digitado) => {
    const inicio = gatilho.value?.from;
    const deNovo =
      digitado === '@' &&
      !mostrarPessoas.value &&
      !privada() &&
      Boolean(grupo()) &&
      de === inicio + 1 &&
      ate === de &&
      view.state.doc.textBetween(inicio, de) === '@' &&
      !marcacaoNoCursor(view.state, rotulos());
    if (!deNovo) return false;
    // Só o @: a palavra que já estava depois dele fica.
    gatilho.value = { from: inicio, to: de };
    termo.value = '';
    arrobaNova.value = true;
    aberta.value = true;
    return true;
  };

  const trocarGatilho = texto => {
    const view = editor();
    const { state } = view;
    const { from, to } = gatilho.value;
    const fim = Math.min(to, state.doc.content.size);
    // Sem herdar o negrito de antes do @.
    view.dispatch(state.tr.replaceWith(from, fim, state.schema.text(texto)));
    view.focus();
  };

  return {
    mostrarPessoas,
    plugin: corNoCampo(rotulos, reabrir),
    conferirCursor: view => {
      arrobaNova.value =
        view.state.selection.from === gatilho.value.from + 1 &&
        !marcacaoNoCursor(view.state, rotulos());
    },
    // Fechou sem escolher: o que foi digitado na busca volta para a mensagem.
    fecharPessoas: digitado => {
      const mudou = digitado !== termo.value;
      aberta.value = false;
      if (mudou) trocarGatilho(`@${digitado}`);
      else editor()?.focus();
    },
    marcarPessoa: pessoa => {
      grupo().escolher(pessoa);
      trocarGatilho(`${pessoa.rotulo} `);
    },
  };
};
