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
  // O cursor passou por um nome já marcado: não é um @ novo.
  const emNomeMarcado = ref(false);
  const rotulos = () => (privada() ? [] : grupo()?.rotulos() || []);

  const mostrarPessoas = computed(
    () => aberta.value && !privada() && Boolean(grupo()) && !emNomeMarcado.value
  );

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
    plugin: corNoCampo(rotulos),
    conferirCursor: view => {
      emNomeMarcado.value = Boolean(marcacaoNoCursor(view.state, rotulos()));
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
