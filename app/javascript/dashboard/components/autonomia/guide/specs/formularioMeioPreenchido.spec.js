// #4084 — o Guia muda a conta com um formulário aberto pela metade. Telas de
// verdade: o que a pessoa digitou fica, e o campo que ela não mexeu mostra o que
// o Guia acabou de mudar.
import { computed, h, reactive, resolveComponent } from 'vue';
import { createMemoryHistory, createRouter } from 'vue-router';
import { createStore } from 'vuex';
import { flushPromises, mount } from '@vue/test-utils';
import AutoResolve from 'dashboard/routes/dashboard/settings/account/components/AutoResolve.vue';
import ContaGeral from 'dashboard/routes/dashboard/settings/account/Index.vue';
import FuncaoNova from 'dashboard/routes/dashboard/settings/customRoles/CustomRoleEditor.vue';
import HorarioDoCanal from 'dashboard/routes/dashboard/settings/inbox/components/HorarioDoCanal.vue';
import ProfilePicker from 'dashboard/routes/dashboard/settings/customRoles/component/ProfilePicker.vue';
import PanelTune from 'dashboard/routes/dashboard/autonomia/components/panel/PanelTune.vue';
import SmtpSettings from 'dashboard/routes/dashboard/settings/inbox/SmtpSettings.vue';
import { avisarContaMudou } from '../contaMudou';
import { useTelaEmDia } from '../useTelaEmDia';

vi.mock('dashboard/composables', () => ({
  useAlert: vi.fn(),
  useTrack: vi.fn(),
}));

const CONTA = {
  id: 1,
  name: 'Loja da Ana',
  locale: 'pt_BR',
  domain: 'loja.test',
  support_email: 'ajuda@loja.test',
  features: {
    custom_roles: true,
    inbound_emails: true,
    custom_reply_domain: true,
    custom_reply_email: true,
  },
  custom_attributes: {},
  settings: { auto_resolve_after: 60, auto_resolve_message: 'Encerrando.' },
};
const CAIXA = {
  id: 5,
  name: 'Atendimento',
  // Facebook: a mensagem é um textarea simples.
  channel_type: 'Channel::FacebookPage',
  working_hours_enabled: true,
  out_of_office_message: 'Voltamos às 9h.',
  timezone: 'America/Sao_Paulo',
  working_hours: [],
  smtp_enabled: true,
  smtp_address: 'smtp.loja.test',
  smtp_port: 587,
  smtp_login: 'contato@loja.test',
  smtp_password: 'senha',
  smtp_domain: 'loja.test',
};
const AGENTE = {
  id: 3,
  name: 'Bia',
  mode: 'guided',
  greeting: 'Oi!',
  fallback_message: 'Vou chamar alguém.',
  config: {},
};

window.chatwootConfig = {
  enabledLanguages: [{ name: 'Português', iso_639_1_code: 'pt_BR' }],
};

let banco;
let wrapper;

// A store de verdade troca o objeto inteiro quando relê: aqui também.
const criarStore = () => {
  const tela = reactive({
    conta: banco.conta,
    caixa: banco.caixa,
    agente: banco.agente,
    etiquetas: [],
    funcoes: [],
  });
  const reler = {
    'accounts/get': () => {
      tela.conta = { ...banco.conta };
    },
    'inboxes/revalidate': () => {
      tela.caixa = { ...banco.caixa };
    },
    'autonomiaAgents/show': () => {
      tela.agente = { ...banco.agente };
    },
    'labels/revalidate': () => {
      tela.etiquetas = [...banco.etiquetas];
    },
    'customRole/getCustomRole': () => {
      tela.funcoes = [...banco.funcoes];
    },
  };
  const store = createStore({
    getters: {
      getCurrentAccountId: () => 1,
      getCurrentRole: () => 'administrator',
      getCurrentUser: () => ({
        id: 1,
        accounts: [{ id: 1, role: 'administrator', permissions: [] }],
      }),
      getCurrentUserID: () => 1,
      getCurrentCustomRoleId: () => null,
      getUISettings: () => ({}),
      'globalConfig/get': () => ({}),
      'globalConfig/isOnChatwootCloud': () => false,
      'globalConfig/isACustomBrandedInstance': () => false,
      'accounts/getUIFlags': () => ({}),
      'accounts/getAccount': () => () => tela.conta,
      'accounts/isFeatureEnabledonAccount': () => () => true,
      'inboxes/getUIFlags': () => ({}),
      'labels/getLabels': () => tela.etiquetas,
      'agents/getAgents': () => [],
      'customRole/getCustomRoles': () => tela.funcoes,
      'customRole/getUIFlags': () => ({}),
      'autonomiaAgents/getUIFlags': () => ({}),
      'autonomiaAgents/getInstructionVersions': () => [],
      'autonomiaBuildThreads/getMessages': () => [],
      'autonomiaBuildThreads/getStatus': () => '',
      'autonomiaBuildThreads/getPhase': () => '',
      'autonomiaBuildThreads/getUIFlags': () => ({}),
    },
  });
  store.dispatch = vi.fn(async nome => reler[nome]?.());
  store.tela = tela;
  return store;
};

const CampoSimples = {
  props: ['modelValue'],
  emits: ['update:modelValue'],
  template:
    '<textarea :value="modelValue" @input="$emit(\'update:modelValue\', $event.target.value)" />',
};

const abrir = async (caminho, Tela, propsDe = () => ({}), padrao = caminho) => {
  const store = criarStore();
  const Pagina = {
    setup: () => {
      const props = computed(() => propsDe(store.tela));
      return () => h(Tela, props.value);
    },
  };
  const router = createRouter({
    history: createMemoryHistory(),
    routes: [
      { path: `/app/accounts/:accountId/${padrao}`, component: Pagina },
      { path: '/:resto(.*)*', name: 'custom_roles_list', component: Pagina },
      {
        path: '/app/accounts/:accountId/settings/geral',
        name: 'general_settings_index',
        component: Pagina,
      },
    ],
  });
  await router.push(`/app/accounts/1/${caminho}`);
  wrapper = mount(
    {
      setup() {
        const { versaoDaTela } = useTelaEmDia();
        return () =>
          h(resolveComponent('RouterView'), { key: versaoDaTela.value });
      },
    },
    {
      attachTo: document.body,
      global: {
        plugins: [store, router],
        mocks: { $t: chave => chave },
        stubs: {
          Editor: CampoSimples,
          WootMessageEditor: CampoSimples,
          BuilderChat: true,
          AgentAudienceForm: true,
          AgentScheduleForm: true,
          AgentBookingForm: true,
          AudioTranscription: true,
          AccountId: true,
          BuildInfo: true,
          BaseSettingsHeader: true,
          'woot-input': {
            props: ['modelValue', 'label'],
            emits: ['update:modelValue'],
            template:
              '<input :aria-label="label" :value="modelValue" @input="$emit(\'update:modelValue\', $event.target.value)" />',
          },
        },
      },
    }
  );
  await flushPromises();
};

const valores = () =>
  wrapper.findAll('input, textarea').map(campo => campo.element.value);

// Troca o texto do campo que hoje mostra `de`.
const digitar = async (de, para) => {
  const campo = wrapper
    .findAll('input, textarea')
    .find(item => item.element.value === de);
  campo.element.dispatchEvent(new Event('beforeinput', { bubbles: true }));
  await campo.setValue(para);
  return campo.element;
};

const guiaMudou = async (acao, mudanca) => {
  Object.assign(banco, mudanca);
  avisarContaMudou([acao]);
  await flushPromises();
};

beforeEach(() => {
  banco = {
    conta: CONTA,
    caixa: CAIXA,
    agente: AGENTE,
    etiquetas: [],
    funcoes: [],
  };
});
afterEach(() => wrapper.unmount());

describe('formulário meio preenchido quando o Guia muda a conta', () => {
  it('1. dados da conta: o nome digitado fica e o e-mail novo aparece', async () => {
    await abrir('settings/general', ContaGeral);
    // A tela carrega o idioma antes de mostrar os dados.
    await vi.waitFor(() => expect(valores()).toContain('Loja da Ana'), {
      timeout: 4000,
    });
    const campo = await digitar('Loja da Ana', 'Loja da Ana e');
    await guiaMudou('PATCH conta', {
      conta: { ...CONTA, name: 'Outra', support_email: 'novo@loja.test' },
    });
    expect(campo.isConnected).toBe(true);
    expect(valores()).toContain('Loja da Ana e');
    await vi.waitFor(() => expect(valores()).toContain('novo@loja.test'));
    expect(valores()).not.toContain('Outra');
  });

  it('2. encerrar sozinho: a etiqueta criada não apaga a mensagem digitada', async () => {
    await abrir('settings/general', AutoResolve);
    const campo = await digitar('Encerrando.', 'Vamos encerrar por aq');
    await guiaMudou('POST labels', {
      etiquetas: [{ title: 'vip', color: '#111111' }],
    });
    expect(campo.isConnected).toBe(true);
    expect(valores()).toContain('Vamos encerrar por aq');
  });

  it('3. horário do canal: a mensagem digitada fica', async () => {
    await abrir('settings/inboxes/5', HorarioDoCanal, ({ caixa }) => ({
      inbox: caixa,
    }));
    const campo = await digitar('Voltamos às 9h.', 'Voltamos segunda às');
    await guiaMudou('PATCH inboxes/:id', {
      caixa: { ...CAIXA, name: 'Vendas', out_of_office_message: 'Até logo.' },
    });
    expect(campo.isConnected).toBe(true);
    expect(valores()).toContain('Voltamos segunda às');
  });

  it('4. e-mail de envio: o endereço digitado fica e o domínio novo aparece', async () => {
    await abrir('settings/inboxes/5', SmtpSettings, ({ caixa }) => ({
      inbox: caixa,
    }));
    const campo = await digitar('smtp.loja.test', 'smtp.outro');
    await guiaMudou('PATCH inboxes/:id', {
      caixa: { ...CAIXA, smtp_domain: 'novo.test' },
    });
    expect(campo.isConnected).toBe(true);
    expect(valores()).toContain('smtp.outro');
    expect(valores()).toContain('novo.test');
  });

  it('5. ajustes do agente: a saudação digitada fica e o outro texto se atualiza', async () => {
    await abrir(
      'agents/3',
      PanelTune,
      ({ agente }) => ({ agent: agente, agentId: 3 }),
      'agents/:agentId'
    );
    const campo = await digitar('Oi!', 'Oi, aqui é a');
    await guiaMudou('PATCH autonomia/agents/:id', {
      agente: { ...AGENTE, greeting: 'Olá', fallback_message: 'Já volto.' },
    });
    expect(campo.isConnected).toBe(true);
    expect(valores()).toContain('Oi, aqui é a');
    expect(valores()).toContain('Já volto.');
  });

  it('6. função nova: o nome digitado fica quando o Guia cria outra função', async () => {
    await abrir('settings/custom-roles/new', FuncaoNova);
    wrapper.findComponent(ProfilePicker).vm.$emit('choose', 'AGENT');
    await flushPromises();
    const campo = wrapper.find('input[type="text"], input:not([type])');
    campo.element.dispatchEvent(new Event('beforeinput', { bubbles: true }));
    await campo.setValue('Supervisor de lo');
    await guiaMudou('POST custom_roles', {
      funcoes: [{ id: 9, name: 'Outra', permissions: [] }],
    });
    expect(campo.element.isConnected).toBe(true);
    expect(campo.element.value).toBe('Supervisor de lo');
  });

  it('com o formulário intocado, a tela mostra o que o Guia mudou', async () => {
    await abrir('settings/inboxes/5', SmtpSettings, ({ caixa }) => ({
      inbox: caixa,
    }));
    await guiaMudou('PATCH inboxes/:id', {
      caixa: { ...CAIXA, smtp_address: 'smtp.novo.test' },
    });
    expect(valores()).toContain('smtp.novo.test');
  });
});
