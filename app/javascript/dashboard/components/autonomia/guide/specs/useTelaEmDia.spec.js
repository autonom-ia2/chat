// O Guia mudou a conta: só o que mudou se atualiza, e ninguém perde o que
// digitou (#4084).
import { h, onMounted, ref, resolveComponent } from 'vue';
import { createMemoryHistory, createRouter } from 'vue-router';
import { createStore } from 'vuex';
import { flushPromises, mount } from '@vue/test-utils';
import { avisarContaMudou, useContaMudou } from '../contaMudou';
import { useRascunhoNaTela } from '../telaEmUso';
import { useTelaEmDia } from '../useTelaEmDia';
import Moldura from 'dashboard/routes/dashboard/settings/SettingsWrapper.vue';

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
    <input class="busca" type="search" />
    <input class="caixa" type="checkbox" />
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
  ['agente', 'agents/:agentId', tela('agente')],
  ['agentes', 'agents', tela('agentes')],
].map(([name, path, component]) => ({ name, path: C + path, component }));
// A ficha do contato: a rota filha só dá o endereço, quem aparece é a de cima.
ROTAS.push({
  path: `${C}contacts/:contactId`,
  component: tela('contato'),
  children: [{ path: '', component: tela('nunca') }],
});
// Configurações de verdade: a moldura guarda as telas abertas.
ROTAS.push({
  path: `${C}guardadas`,
  component: Moldura,
  children: [
    { path: `${C}settings/general`, component: tela('conta') },
    { path: `${C}settings/macros`, component: tela('macros') },
  ],
});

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

  it('o nome novo da etiqueta aparece sem refazer a lista nem perder a busca', async () => {
    await abrir('settings/labels/list');
    const busca = await digitar('vip', '.busca');
    await mudar('PUT nomes_de_etiquetas/:label_id');
    expect(montagens.total.etiquetas).toBe(1);
    expect(busca.value).toBe('vip');
  });

  it('marcar tudo como lido atualiza o número do sino em qualquer tela', async () => {
    await abrir('settings/teams/list');
    await mudar('POST notifications/read_all');
    expect(despachos).toEqual([['notifications/unReadCount']]);
    expect(montagens.total.times).toBe(1);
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

  it('a ficha do contato, com rota filha que não aparece, se atualiza', async () => {
    await abrir('contacts/12');
    await mudar('PATCH contacts/:id');
    expect(montagens.total.contato).toBe(2);
  });

  it('caixa marcada segura a tela; desmarcada, a tela se atualiza', async () => {
    await abrir('autonomia/insurance');
    const caixa = wrapper.find('.caixa');
    await caixa.setValue(true);
    await mudar('POST autonomia/insurance');
    expect(montagens.total.seguros).toBe(1);
    expect(caixa.element.checked).toBe(true);
    await caixa.setValue(false);
    await mudar('POST autonomia/insurance');
    expect(montagens.total.seguros).toBe(2);
  });

  it('uma busca digitada não segura a lista', async () => {
    await abrir('settings/labels/list');
    await digitar('vip', '.busca');
    await mudar('POST labels');
    expect(montagens.total.etiquetas).toBe(2);
  });

  it('na ficha do agente relê só ele; na lista, a lista', async () => {
    await abrir('agents/3');
    await digitar('Oi');
    await mudar('PATCH autonomia/agents/:id');
    expect(despachos).toEqual([['autonomiaAgents/show', 3]]);
    await ir('agents');
    despachos = [];
    await digitar('Oi');
    await mudar('PATCH autonomia/agents/:id');
    expect(despachos).toEqual([['autonomiaAgents/get']]);
  });

  describe('com as telas guardadas das Configurações', () => {
    it('refazer uma tela não apaga o formulário pela metade de outra', async () => {
      await abrir('settings/general');
      const campo = await digitar('Loja da');
      await ir('settings/macros');
      await mudar('POST macros');
      expect(montagens.total.macros).toBe(2);
      await ir('settings/general');
      expect(campo.isConnected).toBe(true);
      expect(campo.value).toBe('Loja da');
      expect(montagens.total.conta).toBe(1);
    });

    it('de volta ao formulário, o que ficou pela metade ainda segura a tela', async () => {
      await abrir('settings/general');
      const campo = await digitar('Loja da');
      await ir('settings/macros');
      await mudar('PATCH conta');
      await ir('settings/general');
      await mudar('PATCH conta');
      expect(campo.isConnected).toBe(true);
      expect(montagens.total.conta).toBe(1);
    });

    it('a tela guardada sem nada pela metade volta em dia', async () => {
      await abrir('settings/general');
      await ir('settings/macros');
      await mudar('PATCH conta');
      expect(montagens.total.macros).toBe(1);
      await ir('settings/general');
      expect(montagens.total.conta).toBe(2);
    });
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
