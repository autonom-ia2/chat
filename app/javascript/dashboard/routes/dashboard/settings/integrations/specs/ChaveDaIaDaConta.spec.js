// #3508 — a chave da OpenAI da conta colada e trocada na própria página, sem modal, e a volta
// para a ligação (ou para a página Ligações) depois de salvar.
import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import ptBR from 'dashboard/i18n/locale/pt_BR/ligacaoNoPainel.json';
import ChaveDaIaDaConta from '../ChaveDaIaDaConta.vue';

const rota = { params: { accountId: '1' }, query: {} };
const push = vi.fn();
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push }),
}));
const alerta = vi.fn();
vi.mock('dashboard/composables', () => ({ useAlert: texto => alerta(texto) }));

withFullI18n('pt_BR');

const TEXTO = ptBR.LIGACAO_NO_PAINEL.CHAVE_DA_IA;

const montar = ({
  hooks = [],
  enabled = false,
  query = {},
  acoes = {},
} = {}) => {
  rota.query = query;
  const dispatch = {
    'integrations/createHook': vi.fn(),
    'integrations/updateHook': vi.fn(),
    ...acoes,
  };
  const store = createStore({
    getters: {
      'integrations/getIntegration': () => () => ({
        id: 'crm_kanban_ai',
        enabled,
        hooks,
      }),
      getConversationById: () => id =>
        id === 42 ? { meta: { sender: { name: 'Carlos Pereira' } } } : null,
    },
    actions: Object.fromEntries(
      Object.entries(dispatch).map(([nome, fn]) => [
        nome,
        (_contexto, dados) => fn(dados),
      ])
    ),
  });
  const wrapper = mount(ChaveDaIaDaConta, {
    global: {
      plugins: [store],
      stubs: {
        OpenAiKeyGuide: {
          props: ['guiaAbre', 'vez'],
          emits: ['abriu'],
          template:
            '<div data-passos :data-guia-abre="guiaAbre" :data-vez="vez" @click="$emit(\'abriu\', vez)" />',
        },
      },
    },
  });
  return { wrapper, dispatch };
};

const colar = async (wrapper, chave) => {
  await wrapper.get('input').setValue(chave);
  await wrapper.get('[data-salvar-chave]').trigger('click');
  await flushPromises();
};

describe('ChaveDaIaDaConta', () => {
  beforeEach(() => {
    push.mockClear();
    alerta.mockClear();
  });

  it('sem chave: passo a passo e campo à vista, e salvar cria a chave', async () => {
    const { wrapper, dispatch } = montar();

    expect(wrapper.find('[data-passos]').exists()).toBe(true);
    expect(wrapper.text()).toContain(TEXTO.COLE_AQUI);
    expect(wrapper.find('[data-veio-da-ligacao]').exists()).toBe(false);

    await colar(wrapper, '  sk-nova  ');

    expect(dispatch['integrations/createHook']).toHaveBeenCalledWith({
      app_id: 'crm_kanban_ai',
      settings: { api_key: 'sk-nova' },
    });
    expect(alerta).toHaveBeenCalledWith(TEXTO.SALVA);
    expect(push).not.toHaveBeenCalled();
  });

  describe('o "é aqui" dos Primeiros passos (#4087)', () => {
    const NOME = 'integration-ai-key';
    const noCampo = w => w.find(`[data-guia="${NOME}"]`).exists();
    const nosPassos = w => w.find(`[data-guia-abre="${NOME}"]`).exists();

    it('ensina a pôr crédito, depois a criar a chave, e só então mostra onde colar', async () => {
      const { wrapper } = montar();
      const passos = wrapper.get('[data-passos]');
      expect(passos.attributes('data-vez')).toBe('BILLING');
      expect([nosPassos(wrapper), noCampo(wrapper)]).toEqual([true, false]);

      await passos.trigger('click');
      expect(passos.attributes('data-vez')).toBe('CREATE_KEY');
      expect([nosPassos(wrapper), noCampo(wrapper)]).toEqual([true, false]);

      await passos.trigger('click');
      expect([nosPassos(wrapper), noCampo(wrapper)]).toEqual([false, true]);
    });

    it('quem já tem crédito abre direto as chaves, e o campo é o próximo', async () => {
      const { wrapper } = montar();
      wrapper.getComponent('[data-passos]').vm.$emit('abriu', 'CREATE_KEY');
      await flushPromises();
      expect(noCampo(wrapper)).toBe(true);
    });

    it('"Já tenho a chave" vai direto ao campo', async () => {
      const { wrapper } = montar();
      await wrapper.get('[data-ja-tenho-a-chave]').trigger('click');
      expect([nosPassos(wrapper), noCampo(wrapper)]).toEqual([false, true]);
    });

    it('com a chave salva, mostra o campo de troca', () => {
      const { wrapper } = montar({
        hooks: [{ id: 5, settings: { enabled: true } }],
        enabled: true,
      });
      expect(noCampo(wrapper)).toBe(true);
    });
  });

  it('veio da ligação: diz de onde, salva e volta para a conversa', async () => {
    const { wrapper } = montar({ query: { voltar: '42' } });

    expect(wrapper.get('[data-veio-da-ligacao]').text()).toContain(
      'Você veio da ligação com Carlos Pereira.'
    );
    expect(wrapper.get('[data-salvar-chave]').text()).toContain(
      TEXTO.SALVAR_E_VOLTAR
    );

    await colar(wrapper, 'sk-nova');

    expect(push).toHaveBeenCalledWith({
      name: 'inbox_conversation',
      params: { accountId: '1', conversation_id: 42 },
    });
  });

  it('veio de outra tela do painel (#3530): passo a passo à vista, troca a chave e volta para lá', async () => {
    const { wrapper, dispatch } = montar({
      hooks: [{ id: 5, status: true, settings: { api_key: 'sk-velha' } }],
      enabled: true,
      query: { voltar: '/app/accounts/1/agents/7', nome: 'Bia' },
    });

    expect(wrapper.find('[data-passos]').exists()).toBe(true);
    expect(wrapper.get('[data-veio-da-ligacao]').text()).toContain(
      'Bia já pode atender as ligações.'
    );
    expect(wrapper.get('[data-salvar-chave]').text()).toContain(
      TEXTO.SALVAR_E_VOLTAR_DE_ONDE_VEIO
    );

    await colar(wrapper, 'sk-nova');

    expect(dispatch['integrations/updateHook']).toHaveBeenCalled();
    expect(push).toHaveBeenCalledWith('/app/accounts/1/agents/7');
  });

  it('"Voltar sem conectar" volta para a página Ligações sem salvar nada', async () => {
    const { wrapper, dispatch } = montar({ query: { voltar: 'ligacoes' } });

    expect(wrapper.text()).toContain(TEXTO.VEIO_DAS_LIGACOES);
    await wrapper.get('[data-voltar-sem-ativar]').trigger('click');

    expect(push).toHaveBeenCalledWith({
      name: 'calls_dashboard_index',
      params: { accountId: '1' },
    });
    expect(dispatch['integrations/createHook']).not.toHaveBeenCalled();
  });

  it('com chave já salva, a faixa ainda tem saída: "Voltar sem trocar a chave" (#3530)', async () => {
    const { wrapper, dispatch } = montar({
      hooks: [{ id: 5, status: true, settings: { api_key: 'sk-velha' } }],
      enabled: true,
      query: { voltar: '/app/accounts/1/agents/7' },
    });

    const saida = wrapper.get('[data-voltar-sem-ativar]');
    expect(saida.text()).toBe(TEXTO.VOLTAR_SEM_TROCAR);
    await saida.trigger('click');

    expect(push).toHaveBeenCalledWith('/app/accounts/1/agents/7');
    expect(dispatch['integrations/updateHook']).not.toHaveBeenCalled();
  });

  it('chave recusada (o registro fica, a IA desligada): a saída continua "Voltar sem conectar"', () => {
    const { wrapper } = montar({
      hooks: [{ id: 5, status: true, settings: { api_key: 'sk-velha' } }],
      enabled: false,
      query: { voltar: '/app/accounts/1/agents/7', motivo: 'chave_invalida' },
    });

    expect(wrapper.get('[data-voltar-sem-ativar]').text()).toBe(
      TEXTO.VOLTAR_SEM_ATIVAR
    );
  });

  it('trocar a chave mantém o endereço já salvo e religa a IA', async () => {
    const hook = {
      id: 5,
      settings: { api_base: 'https://proxy.example', enabled: false },
    };
    const { wrapper, dispatch } = montar({
      hooks: [hook],
      enabled: true,
      query: { chave: 'trocar' },
    });

    expect(wrapper.text()).toContain(TEXTO.TROCAR_TITULO);
    expect(wrapper.find('[data-passos]').exists()).toBe(true);
    await colar(wrapper, 'sk-trocada');

    expect(dispatch['integrations/updateHook']).toHaveBeenCalledWith({
      hookId: 5,
      status: 'enabled',
      settings: {
        api_base: 'https://proxy.example',
        api_key: 'sk-trocada',
        enabled: true,
      },
    });
  });

  it('com a chave funcionando, só o campo de troca, sem o passo a passo', () => {
    const { wrapper } = montar({
      hooks: [{ id: 5, settings: { enabled: true } }],
      enabled: true,
    });

    expect(wrapper.find('[data-passos]').exists()).toBe(false);
    expect(wrapper.text()).toContain(TEXTO.SUBSTITUI);
  });

  it('chave recusada pela OpenAI diz o que conferir e fica na página', async () => {
    const recusada = vi.fn().mockRejectedValue({ response: { status: 422 } });
    const { wrapper } = montar({
      query: { voltar: '42' },
      acoes: { 'integrations/createHook': recusada },
    });

    await colar(wrapper, 'sk-errada');

    expect(wrapper.text()).toContain(TEXTO.RECUSADA);
    expect(push).not.toHaveBeenCalled();
  });

  it('falha de rede pede para tocar em Salvar de novo', async () => {
    const semRede = vi.fn().mockRejectedValue(new Error('rede'));
    const { wrapper } = montar({
      acoes: { 'integrations/createHook': semRede },
    });

    await colar(wrapper, 'sk-nova');

    expect(wrapper.text()).toContain(TEXTO.NAO_SALVOU);
    expect(wrapper.text().toLowerCase()).not.toContain('erro');
  });
});
