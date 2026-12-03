// O @ no campo de escrever, com o editor real: escolher, formatar, apagar e o texto que sai.
import { nextTick, ref } from 'vue';
import {
  EditorState,
  EditorView,
  MessageMarkdownSerializer,
  MessageMarkdownTransformer,
  Selection,
  messageSchema,
} from '@chatwoot/prosemirror-schema';
import { marcacoesDoTexto, prepararPessoas } from '../marcacoes';
import { useMarcarNoCampo } from '../useMarcarNoCampo';

const ANA = { id: '1@lid', rotulo: '@Ana Souza (final 0002)' };

describe('marcar no campo', () => {
  let view;
  let escolhidas;
  let privada;
  let campo;
  const gatilho = ref(null);
  const aberta = ref(false);
  const termo = ref('');

  const abrir = markdown => {
    const doc = new MessageMarkdownTransformer(messageSchema).parse(markdown);
    view = new EditorView(document.createElement('div'), {
      state: EditorState.create({ doc, plugins: [campo.plugin] }),
    });
    view.dispatch(view.state.tr.setSelection(Selection.atEnd(view.state.doc)));
  };
  const texto = () => MessageMarkdownSerializer.serialize(view.state.doc);
  const azuis = () =>
    [...view.dom.querySelectorAll('.text-n-blue-11')].map(no => no.textContent);
  const digitarArroba = (digitado = '') => {
    // O markdown não guarda o espaço do fim.
    view.dispatch(view.state.tr.insertText(' '));
    const { from } = view.state.selection;
    view.dispatch(view.state.tr.insertText(`@${digitado}`));
    gatilho.value = { from, to: from + 1 + digitado.length };
    termo.value = digitado;
    aberta.value = true;
    campo.conferirCursor(view);
  };
  const apagar = teclas =>
    view.someProp('handleKeyDown', tecla =>
      tecla(view, new KeyboardEvent('keydown', { key: 'Backspace', ...teclas }))
    );

  beforeEach(() => {
    escolhidas = [];
    privada = false;
    aberta.value = false;
    const grupo = {
      rotulos: () => escolhidas.map(({ rotulo }) => rotulo),
      escolher: pessoa => escolhidas.push(pessoa),
    };
    campo = useMarcarNoCampo({
      grupo: () => grupo,
      editor: () => view,
      gatilho,
      aberta,
      termo,
      privada: () => privada,
    });
  });
  afterEach(() => view?.destroy());

  it('o nome escolhido entra no lugar do @, azul, e o texto guarda só o nome', () => {
    abrir('oi');
    digitarArroba('an');
    campo.marcarPessoa(ANA);

    expect(texto().trim()).toBe('oi @Ana Souza (final 0002)');
    expect(azuis()).toEqual(['@Ana Souza (final 0002)']);
    expect(marcacoesDoTexto(texto(), escolhidas)).toEqual([
      { id: '1@lid', text: '@Ana Souza (final 0002)' },
    ]);
  });

  it('negrito em volta não pega no nome, que perderia a marcação no WhatsApp', () => {
    escolhidas = [ANA];
    abrir('oi @Ana Souza (final 0002) tchau');
    const { tr, doc } = view.state;
    view.dispatch(
      tr.addMark(1, doc.content.size, messageSchema.marks.strong.create())
    );

    expect(texto()).toBe('**oi** @Ana Souza (final 0002) **tchau**');
    expect(marcacoesDoTexto(texto(), escolhidas)).toHaveLength(1);
  });

  it('apagar no fim do nome tira a marcação inteira; fora dele, nada muda', () => {
    escolhidas = [ANA];
    abrir('oi @Ana Souza (final 0002)');
    // Apagar a palavra ou a linha é do navegador.
    ['metaKey', 'ctrlKey', 'altKey'].forEach(tecla =>
      expect(apagar({ [tecla]: true })).toBeFalsy()
    );
    expect(apagar()).toBe(true);
    expect(texto().trim()).toBe('oi');
    expect(apagar()).toBeFalsy();
  });

  it('a lista abre com @ novo, e não quando o cursor passa por um nome já marcado', () => {
    abrir('oi');
    digitarArroba();
    expect(campo.mostrarPessoas.value).toBe(true);

    campo.marcarPessoa(ANA);
    view.dispatch(
      view.state.tr.setSelection(Selection.near(view.state.doc.resolve(8)))
    );
    aberta.value = true;
    campo.conferirCursor(view);
    expect(campo.mostrarPessoas.value).toBe(false);
  });

  const digitar = letra => {
    const { from } = view.state.selection;
    return view.someProp('handleTextInput', ouvir =>
      ouvir(view, from, from, letra)
    );
  };

  it('com o @ que sobrou no campo, outro @ reabre a lista em vez de virar @@', () => {
    abrir('oi');
    digitarArroba();
    expect(digitar('@')).toBeFalsy();

    campo.fecharPessoas('');
    expect(campo.mostrarPessoas.value).toBe(false);
    expect(digitar('a')).toBeFalsy();
    expect(digitar('@')).toBe(true);
    expect(campo.mostrarPessoas.value).toBe(true);
    expect(texto().trim()).toBe('oi @');

    campo.fecharPessoas('');
    privada = true;
    expect(digitar('@')).toBeFalsy();
  });

  it('ao reabrir, a palavra que já estava depois do @ fica', () => {
    abrir('oi @Marcos');
    const depoisDoArroba = Selection.near(view.state.doc.resolve(5));
    view.dispatch(view.state.tr.setSelection(depoisDoArroba));
    gatilho.value = { from: 4, to: 11 };
    termo.value = 'Marcos';

    expect(digitar('@')).toBe(true);
    campo.fecharPessoas('joana ');
    expect(texto()).toBe('oi @joana Marcos');
  });

  it('o @ que sobrou de um @palavra apagado também reabre', () => {
    abrir('oi');
    digitarArroba('joa');
    expect(campo.mostrarPessoas.value).toBe(false);
    const { from } = view.state.selection;
    view.dispatch(view.state.tr.delete(from - 3, from));
    gatilho.value = { from: gatilho.value.from, to: from - 3 };

    expect(digitar('@')).toBe(true);
    expect(campo.mostrarPessoas.value).toBe(true);
  });

  it('um @palavra que já estava no texto não abre a lista', () => {
    abrir('oi');
    digitarArroba('lojaaurora');

    expect(aberta.value).toBe(true);
    expect(campo.mostrarPessoas.value).toBe(false);
  });

  it('na nota privada não abre, não pinta e não mexe no texto', async () => {
    escolhidas = [ANA];
    privada = true;
    abrir('**@Ana Souza (final 0002)**');
    aberta.value = true;
    await nextTick();

    expect(campo.mostrarPessoas.value).toBe(false);
    expect(azuis()).toEqual([]);
    expect(apagar()).toBeFalsy();
    expect(texto()).toBe('**@Ana Souza (final 0002)**');
  });

  it('fechar sem escolher devolve à mensagem o que foi digitado na busca', () => {
    abrir('oi');
    digitarArroba('an');
    campo.fecharPessoas('ana s');

    expect(texto()).toBe('oi @ana s');
    expect(aberta.value).toBe(false);
  });

  // O servidor procura no texto enviado o mesmo nome: nenhum pode mudar ao virar markdown.
  it.each([
    "D'Ávila & Filhos",
    '*Ana* _Souza_ ~x~ `y`',
    '[link](http://x.com)',
    '<b>Ana</b> {{contact.name}} a\\b|c',
    'João 🌻 #1 - 2. 3) + = !',
    'ana_souza_2',
    '1. Primeiro',
  ])('o nome %s sai igual no texto enviado', nome => {
    const [pessoa] = prepararPessoas([{ id: '1@lid', name: nome }], () => '');
    abrir('oi');
    digitarArroba();
    campo.marcarPessoa(pessoa);

    expect(azuis()).toEqual([pessoa.rotulo]);
    expect(marcacoesDoTexto(texto(), escolhidas)).toEqual([
      { id: '1@lid', text: pessoa.rotulo },
    ]);
  });
});
