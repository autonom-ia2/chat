// O Guia mudou a conta: só o que mudou se atualiza, e ninguém perde o que
// digitou (#4084).
import { h, onMounted, ref, resolveComponent } from 'vue';
import { createMemoryHistory, createRouter } from 'vue-router';
import { createStore } from 'vuex';
import { flushPromises, mount } from '@vue/test-utils';
import { avisarContaMudou, useContaMudou } from '../contaMudou';
import { useRascunhoNaTela } from '../telaEmUso';
import { useTelaEmDia } from '../useTelaEmDia';

const montagens = vi.hoisted(() => ({ total: {} }));
const relidas = vi.fn();
const rascunho = ref(false);

const tela = (nome, extra = () => {}) => ({
  setup() {
    extra();
    onMounted(() => {
      montagens.total[nome] = (montagens.total[nome] || 0) + 1;
    });
  },
  template: `<div>
    <input class="campo" />
    <button role="switch" type="button" />
    <div data-guia-painel><textarea class="guia" /></div>
  </div>`,
});

const C = '/app/accounts/1/';
const ROTAS = [
  ['etiquetas', 'settings/labels/list', tela('etiquetas')],
  ['times', 'settings/teams/list', tela('times')],
  ['seguros', 'autonomia/insurance', tela('seguros')],
  ['home', 'dashboard', tela('conversas')],
  ['funil', 'crm', tela('funil', () => useContaMudou(['crm'], relidas))],
  [
    'editor',
    'automacoes/livre/3',
    tela('editor', () => useRascunhoNaTela(() => rascunho.value)),
  ],
  ['aba', 'fidelidade/:aba', tela('fidelidade')],
].map(([name, path, component]) => ({ name, path: C + path, component }));

let wrapper;
let router;
let despachos;

const abrir = async caminho => {
  despachos = [];
  montagens.total = {};
  router = createRouter({ history: createMemoryHistory(), routes: ROTAS });
  await router.push(C + caminho);
  const store = createStore({});
  store.dispatch = vi.fn((...args) => {
    despachos.push(args);
    return Promise.resolve();
  });
  wrapper = mount(
    {
      setup() {
        const { versaoDaTela } = useTelaEmDia();
        return () =>
          h(resolveComponent('RouterView'), { key: versaoDaTela.value });
      },
    },
    { attachTo: document.body, global: { plugins: [store, router] } }
  );
  await flushPromises();
};

const mudar = async (...acoes) => {
  avisarContaMudou(acoes);
  await flushPromises();
};

const digitar = async (texto, seletor = '.campo') => {
  const campo = wrapper.find(seletor);
  campo.element.dispatchEvent(new Event('beforeinput', { bubbles: true }));
  await campo.setValue(texto);
  return campo.element;
};

const ir = async caminho => {
  await router.push(C + caminho);
  await flushPromises();
};

afterEach(() => {
  wrapper.unmount();
  relidas.mockReset();
  rascunho.value = false;
});

describe('useTelaEmDia', () => {
  it('a lista aberta aparece em dia', async () => {
    await abrir('settings/labels/list');
    await mudar('POST labels');
    expect(montagens.total.etiquetas).toBe(2);
    expect(despachos.map(([nome]) => nome)).toEqual(['labels/revalidate']);
  });

  it('a tela que não mostra o que mudou não é tocada', async () => {
    await abrir('settings/teams/list');
    await mudar('POST labels', 'POST crm/pipelines');
    expect(montagens.total.times).toBe(1);
    // O menu e as escolhas usam as etiquetas em qualquer tela.
    expect(despachos.map(([nome]) => nome)).toEqual(['labels/revalidate']);
  });

  it('a tela que sabe se reler não é refeita', async () => {
    await abrir('crm');
    await mudar('POST crm/pipelines', 'POST crm/pipelines/:id/stages');
    expect(relidas).toHaveBeenCalledTimes(1);
    expect(montagens.total.funil).toBe(1);
  });

  it('com texto digitado a tela espera, e a volta a ela já vem em dia', async () => {
    await abrir('settings/labels/list');
    const campo = await digitar('meio cam');
    await mudar('POST labels');
    expect(campo.isConnected).toBe(true);
    expect(campo.value).toBe('meio cam');
    expect(montagens.total.etiquetas).toBe(1);

    await ir('settings/teams/list');
    expect(montagens.total.times).toBe(1);
    await ir('settings/labels/list');
    // Uma montagem só na volta: não busca duas vezes.
    expect(montagens.total.etiquetas).toBe(2);
  });

  it('sair de um formulário pela metade monta a tela de destino uma vez só', async () => {
    await abrir('settings/teams/list');
    await digitar('time de');
    await mudar('POST labels');
    await ir('settings/labels/list');
    expect(montagens.total.times).toBe(1);
    expect(montagens.total.etiquetas).toBe(1);
  });

  it('texto apagado de volta não segura a tela', async () => {
    await abrir('settings/labels/list');
    await digitar('oi');
    await digitar('');
    await mudar('POST labels');
    expect(montagens.total.etiquetas).toBe(2);
  });

  it('uma escolha feita também segura a tela', async () => {
    await abrir('settings/labels/list');
    await wrapper.find('[role="switch"]').trigger('click');
    await mudar('POST labels');
    expect(montagens.total.etiquetas).toBe(1);
  });

  it('o que se escreve para o Guia não segura a tela', async () => {
    await abrir('settings/labels/list');
    await digitar('crie outra', '.guia');
    await mudar('POST labels');
    expect(montagens.total.etiquetas).toBe(2);
  });

  it('o rascunho que a tela declara segura a tela', async () => {
    await abrir('automacoes/livre/3');
    rascunho.value = true;
    await mudar('PATCH autonomia/automacoes/:id');
    expect(montagens.total.editor).toBe(1);
    rascunho.value = false;
    await mudar('PATCH autonomia/automacoes/:id');
    expect(montagens.total.editor).toBe(2);
  });

  it('trocar de aba no mesmo formulário não perde o que foi digitado', async () => {
    await abrir('fidelidade/regras');
    const campo = await digitar('10 pontos');
    await mudar('PATCH fidelidade/programa');
    await ir('fidelidade/cupons');
    expect(campo.isConnected).toBe(true);
    expect(campo.value).toBe('10 pontos');
  });

  it('sem saber o que mudou, atualiza a tela aberta', async () => {
    await abrir('autonomia/insurance');
    await mudar();
    expect(montagens.total.seguros).toBe(2);
  });

  it('a conversa aberta nunca é refeita: ela chega em tempo real', async () => {
    await abrir('dashboard');
    await mudar();
    await mudar('POST conversations/:conversation_id/labels');
    expect(montagens.total.conversas).toBe(1);
  });
});
