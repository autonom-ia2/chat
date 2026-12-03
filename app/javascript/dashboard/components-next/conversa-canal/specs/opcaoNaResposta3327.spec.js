import { mount } from '@vue/test-utils';
import { nextTick, reactive } from 'vue';
import { createStore } from 'vuex';
import { LOCAL_STORAGE_KEYS } from 'dashboard/constants/localStorage';
import Editor from 'dashboard/components/widgets/WootWriter/Editor.vue';
import { appendSignature } from 'dashboard/helper/editorHelper';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { LocalStorage } from 'shared/helpers/localStorage';
import { emitter } from 'shared/helpers/mitt';
import { escreverOpcao, respondeComOpcao } from '../opcaoNaResposta';

// #3327: a opção tocada entra na caixa de resposta real, como texto puro e sem assinatura.
vi.mock('vue-router', () => ({
  useRoute: () => ({ params: { accountId: 1 } }),
  useRouter: () => ({ push: vi.fn() }),
}));

let view = null;
// O componente guarda o EditorView só para ele; a subclasse o mostra ao teste.
vi.mock('@chatwoot/prosemirror-schema', async importOriginal => {
  const original = await importOriginal();
  class EditorViewVisivel extends original.EditorView {
    constructor(...args) {
      super(...args);
      view = this;
    }
  }
  return { ...original, EditorView: EditorViewVisivel };
});

const semMedida = { top: 0, bottom: 0, left: 0, right: 0, width: 0, height: 0 };
Range.prototype.getClientRects = () => [semMedida];
Range.prototype.getBoundingClientRect = () => semMedida;
Element.prototype.scrollIntoView = () => {};

const CONVERSA = 77;
const ASSINATURA = 'Bianca Prado\nLoja Aurora';
// O que o painel escreve embaixo do texto com a assinatura ligada (não há assinatura em cima).
const RODAPE = appendSignature('', ASSINATURA, 'Channel::Api').trim();

let caixa = null;
let preferencias = null;
const montar = async ({
  texto = '',
  ligada = true,
  assinatura = ASSINATURA,
} = {}) => {
  preferencias = reactive({ channel_api_signature_enabled: ligada });
  const comRodape = ligada && assinatura ? `${texto}\n\n${RODAPE}` : texto;
  caixa = mount(Editor, {
    props: {
      modelValue: comRodape,
      'onUpdate:modelValue': modelValue => caixa.setProps({ modelValue }),
      conversationId: CONVERSA,
      channelType: 'Channel::Api',
      signature: assinatura,
      allowSignature: true,
      enableInsertEvents: true,
      focusOnMount: false,
    },
    global: {
      plugins: [
        createStore({
          getters: {
            getUISettings: () => preferencias,
            getSelectedChat: () => ({}),
            'globalConfig/get': () => ({}),
            'globalConfig/isOnChatwootCloud': () => false,
            'accounts/getAccount': () => () => ({}),
            'accounts/getUIFlags': () => ({}),
            'accounts/isFeatureEnabledonAccount': () => () => false,
            'draftMessages/getReplyEditorMode': () => 'reply',
          },
        }),
      ],
    },
    attachTo: document.body,
  });
  await nextTick();
};

const assentar = async () => {
  await nextTick();
  await nextTick();
  await nextTick();
};
const citar = async mensagem => {
  if (mensagem)
    LocalStorage.updateJsonStore(
      LOCAL_STORAGE_KEYS.MESSAGE_REPLY_TO,
      CONVERSA,
      mensagem
    );
  else
    LocalStorage.deleteFromJsonStore(
      LOCAL_STORAGE_KEYS.MESSAGE_REPLY_TO,
      CONVERSA
    );
  emitter.emit(BUS_EVENTS.TOGGLE_REPLY_TO_MESSAGE);
  await assentar();
};
const tocar = async (titulo, mensagem = 2) => {
  await citar(mensagem);
  escreverOpcao({ conversa: CONVERSA, mensagem, titulo });
  await assentar();
};
const sai = () => caixa.props('modelValue');
const linhas = () => view.state.doc.content.content.map(no => no.textContent);
// A linha trocada como quem seleciona e digita por cima.
const trocarLinha = async (antes, depois) => {
  let de = null;
  view.state.doc.forEach((no, posicao) => {
    if (no.textContent === antes) de = posicao + 1;
  });
  view.dispatch(view.state.tr.insertText(depois, de, de + antes.length));
  await assentar();
};

describe('a opção tocada na caixa de resposta (#3327)', () => {
  beforeEach(() => localStorage.clear());
  afterEach(() => caixa.unmount());

  it.each(['1. Vendas', '- *Outro* _x_ #3', 'Manter'])(
    '"%s" sai igual ao título, sem a assinatura que está ligada',
    async titulo => {
      await montar();
      expect(sai()).toContain(RODAPE);
      await tocar(titulo);

      expect(sai()).toBe(titulo);
      expect(linhas()).toEqual([titulo]);
      expect(preferencias.channel_api_signature_enabled).toBe(true);
    }
  );

  it('com a assinatura desligada, ou sem assinatura escrita, só a opção', async () => {
    await montar({ ligada: false });
    await tocar('Manter');
    expect(sai()).toBe('Manter');
    caixa.unmount();

    localStorage.clear();
    await montar({ assinatura: '' });
    await tocar('Manter');
    await citar(null);
    expect(sai()).toBe('Manter');
  });

  it('o segundo toque troca a opção, na mesma mensagem e em outra', async () => {
    await montar();
    await tocar('1. Vendas');
    await tocar('2. Suporte');
    expect(sai()).toBe('2. Suporte');
    await tocar('3. Entrega', 5);
    expect(sai()).toBe('3. Entrega');
  });

  it('o que a pessoa já tinha escrito fica, e só a assinatura sai', async () => {
    await montar({ texto: 'Oi' });
    await tocar('Manter');
    expect(linhas()).toEqual(['Oi', 'Manter']);
    await tocar('Mudar o dia');
    expect(sai()).toBe('Oi\n\nMudar o dia');
  });

  it('completar a opção mantém a resposta sem assinatura', async () => {
    await montar();
    await tocar('Manter');
    view.dispatch(view.state.tr.insertText(', por favor'));
    await assentar();
    expect(sai()).toBe('Manter, por favor');

    await tocar('Mudar o dia');
    expect(sai()).toBe('Mudar o dia, por favor');
  });

  it('reabrir com uma linha de Shift+Enter depois da opção não deixa barra no campo', async () => {
    await montar();
    await tocar('1. Vendas');
    const { schema } = view.state;
    view.dispatch(
      view.state.tr.insert(view.state.doc.content.size - 1, [
        schema.node('hard_break'),
        schema.text('obrigado'),
      ])
    );
    await assentar();
    const rascunho = sai();
    caixa.unmount();

    await montar({ texto: rascunho, ligada: false });
    expect(view.dom.textContent).toBe('1. Vendasobrigado');
    expect(view.dom.querySelectorAll('p')).toHaveLength(1);
    view.dispatch(
      view.state.tr.insertText('!', view.state.doc.content.size - 1)
    );
    await assentar();
    expect(sai()).toBe(`${rascunho}!`);
  });

  it('a opção "1" apagada não se confunde com "10h", nem com ela no meio da frase', async () => {
    await montar();
    await tocar('1');
    await trocarLinha('1', '10h');
    expect(sai()).toBe(`10h\n\n${RODAPE}`);

    await tocar('1');
    expect(sai()).toBe('10h\n\n1');
    await trocarLinha('1', 'Quero o 1');
    expect(sai()).toBe(`10h\n\nQuero o 1\n\n${RODAPE}`);
  });

  it('com um texto parecido antes, só a linha igual ao título fica literal', async () => {
    await montar();
    await tocar('1. Vendas');
    caixa.unmount();
    await montar({
      texto: '1. Vendas, certo?\n\n1. Vendas',
      ligada: false,
    });
    expect(view.state.doc.lastChild.textContent).toBe('1. Vendas');
  });

  it('tocada sem o campo na tela, entra quando ele volta; com a citação fechada, não', async () => {
    await montar();
    caixa.unmount();
    await tocar('1. Vendas');
    await montar();
    expect(linhas()).toEqual(['1. Vendas']);
    caixa.unmount();

    localStorage.clear();
    await tocar('2. Suporte');
    await citar(null);
    await montar();
    expect(linhas()).not.toContain('2. Suporte');
    expect(sai()).toContain(RODAPE);
  });

  it('fechar a citação traz a assinatura de volta, uma vez, e não muda a opção', async () => {
    await montar();
    await tocar('1. Vendas');
    await citar(null);
    expect(linhas()).toEqual(['1. Vendas', '--', 'Bianca PradoLoja Aurora']);
    expect(sai()).toBe(`1. Vendas\n\n${RODAPE}`);
    await citar(null);
    expect(sai()).toBe(`1. Vendas\n\n${RODAPE}`);

    await tocar('2. Suporte');
    expect(sai()).toBe('2. Suporte');
  });

  it('apagar a opção e escrever outra coisa traz a assinatura de volta', async () => {
    await montar();
    await tocar('Manter');
    await trocarLinha('Manter', 'Prefiro falar por telefone');
    expect(sai()).toBe(`Prefiro falar por telefone\n\n${RODAPE}`);
    await trocarLinha('Prefiro falar por telefone', 'Manter');
    expect(sai()).toBe(`Manter\n\n${RODAPE}`);
  });

  it('enviar limpa a caixa, e a mensagem seguinte tem a assinatura uma vez só', async () => {
    await montar();
    await tocar('Manter');
    // Como a caixa faz ao enviar: texto novo só com a assinatura e a citação fechada.
    caixa.setProps({ modelValue: `\n\n${RODAPE}` });
    await citar(null);
    expect(sai().trim()).toBe(RODAPE);
    expect(respondeComOpcao(CONVERSA, 'Manter')).toBe(false);
  });

  it('ligar ou desligar a assinatura com a opção escrita não muda a resposta', async () => {
    await montar({ ligada: false });
    await tocar('1. Vendas');
    preferencias.channel_api_signature_enabled = true;
    await assentar();
    expect(sai()).toBe('1. Vendas');
    expect(linhas()).toEqual(['1. Vendas']);
  });

  it('escrever na nota não mexe na opção que ficou na resposta', async () => {
    await montar();
    await tocar('Manter');
    await caixa.setProps({ isPrivate: true, modelValue: '' });
    view.dispatch(view.state.tr.insertText('Só para a equipe'));
    await assentar();
    expect(sai()).toBe('Só para a equipe');
    expect(respondeComOpcao(CONVERSA, 'Manter')).toBe(true);
  });

  it('a nota que começa igual à opção é lida como nota', async () => {
    await montar();
    await tocar('**Manter**');
    await caixa.setProps({ isPrivate: true, modelValue: '**Manter** a data' });
    await assentar();
    expect(view.dom.querySelector('strong')?.textContent).toBe('Manter');
  });
});
