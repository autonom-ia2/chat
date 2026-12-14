// O nome marcado dentro do campo de escrever (#3329): azul, sem formatação e apagado inteiro, como no WhatsApp.
import { Plugin, PluginKey } from 'prosemirror-state';
import { Decoration, DecorationSet } from 'prosemirror-view';
import { CLASSES_DA_MARCACAO, acharMarcacoes } from './marcacoes';

const textoDoBloco = bloco =>
  bloco.textBetween(0, bloco.content.size, '\0', '\0');

// [início, fim] no documento de cada nome marcado.
const marcacoesDoDocumento = (doc, rotulos) => {
  const achadas = [];
  if (!rotulos.length) return achadas;
  doc.descendants((bloco, posicao) => {
    if (!bloco.isTextblock) return true;
    acharMarcacoes(textoDoBloco(bloco), rotulos).forEach(([inicio, fim]) =>
      achadas.push([posicao + 1 + inicio, posicao + 1 + fim])
    );
    return false;
  });
  return achadas;
};

// O nome marcado que o cursor toca por dentro ou pelo fim.
export const marcacaoNoCursor = (estado, rotulos) => {
  const { empty, from } = estado.selection;
  if (!empty) return null;
  return (
    marcacoesDoDocumento(estado.doc, rotulos).find(
      ([inicio, fim]) => inicio < from && from <= fim
    ) || null
  );
};

// `rotulos()`: os nomes escolhidos nesta conversa ("@Ana Souza"). `aoDigitar`: o handleTextInput do campo.
export const corNoCampo = (rotulos, aoDigitar) =>
  new Plugin({
    key: new PluginKey('marcarNoGrupo'),
    // Negrito colado no nome tira a marcação no WhatsApp: o trecho azul fica sem formatação.
    appendTransaction(transacoes, _, estado) {
      if (!transacoes.some(({ docChanged }) => docChanged)) return null;
      const { tr } = estado;
      marcacoesDoDocumento(estado.doc, rotulos()).forEach(([inicio, fim]) =>
        tr.removeMark(inicio, fim)
      );
      return tr.docChanged ? tr : null;
    },
    props: {
      handleTextInput: aoDigitar,
      handleKeyDown(view, evento) {
        // Com Cmd, Ctrl ou Option, o navegador apaga a palavra ou a linha, como sempre.
        if (evento.key !== 'Backspace') return false;
        if (evento.metaKey || evento.ctrlKey || evento.altKey) return false;
        const marcacao = marcacaoNoCursor(view.state, rotulos());
        if (!marcacao) return false;
        view.dispatch(view.state.tr.delete(...marcacao));
        return true;
      },
      decorations(estado) {
        return DecorationSet.create(
          estado.doc,
          marcacoesDoDocumento(estado.doc, rotulos()).map(([inicio, fim]) =>
            Decoration.inline(inicio, fim, { class: CLASSES_DA_MARCACAO })
          )
        );
      },
    },
  });
