import { ref } from 'vue';
import { createStore } from 'vuex';
import { mount, enableAutoUnmount } from '@vue/test-utils';
import CardDaConversa from '../CardDaConversa.vue';
import conversaCanal from 'dashboard/i18n/locale/pt_BR/conversaCanal.json';
import pessoaProxima from 'dashboard/i18n/locale/pt_BR/pessoaProxima.json';
import { criarI18n, emSaoPaulo, FUSO, t } from './apoio';

// #2202 — o item novo: o mesmo contrato do card antigo (clique, menu, seleção),
// a frase do leitor de tela e as três linhas.
const etapa = ref(null);
vi.mock('dashboard/routes/dashboard/crm/composables/useCrmPermissions', () => ({
  useCrmPermissions: () => ({ canViewCrm: ref(true) }),
}));
vi.mock(
  'dashboard/routes/dashboard/crm/composables/useCrmConversationStages',
  () => ({
    useCrmConversationStage: () => etapa,
  })
);
vi.mock('dashboard/api/crmKanban', () => ({
  default: {
    getPipelines: vi.fn().mockResolvedValue({ data: { payload: [{ id: 1 }] } }),
  },
}));
vi.mock('dashboard/components/widgets/conversation/MessagePreview.vue', () => ({
  default: {
    props: ['message', 'tag'],
    template: '<span data-previa :data-tag="tag">{{ message.content }}</span>',
  },
}));

enableAutoUnmount(afterEach);

const AGORA = emSaoPaulo(2026, 10, 25, 19, 21);
// #4025: a chave `eco_do_whatsapp_sem_autor` e os agentes que o eco procura, por teste.
let ecoSemAutor = false;
let agentes = {};
afterEach(() => {
  ecoSemAutor = false;
  agentes = {};
});
const store = createStore({
  getters: {
    getCurrentUser: () => ({ id: 1, name: 'John' }),
    getCurrentAccountId: () => 1,
    'accounts/getAccount': () => () => ({ id: 1, timezone: FUSO }),
    'inboxes/getInboxes': () => [{ id: 1, channel_type: 'Channel::Whatsapp' }],
    'inboxes/getInbox': () => id =>
      id === 31
        ? { id, channel_type: 'Channel::Api', waha_provider: true }
        : {},
    'agents/getAgentById': () => id => agentes[id] || {},
    'accounts/isFeatureEnabledonAccount': () => (_conta, chave) =>
      chave === 'eco_do_whatsapp_sem_autor' && ecoSemAutor,
    'labels/getLabels': () => [
      {
        id: 9,
        title: 'cobrança',
        color: '#8B3A3A',
        show_on_conversation_list: true,
      },
    ],
  },
});

const chat = (extras = {}) => ({
  id: 22,
  timestamp: emSaoPaulo(2026, 10, 25, 16, 58),
  created_at: emSaoPaulo(2026, 10, 25, 16, 50),
  waiting_since: AGORA - 2 * 3600,
  unread_count: 2,
  status: 'open',
  meta: {},
  additional_attributes: {},
  messages: [
    {
      id: 1,
      message_type: 0,
      content: 'Quero fechar o seguro hoje.',
      created_at: AGORA - 3600,
    },
  ],
  ...extras,
});

const montar = (props = {}, provide = {}, opcoes = {}) =>
  mount(CardDaConversa, {
    ...opcoes,
    props: {
      chat: chat(),
      currentContact: { name: 'Marina Costa' },
      inbox: {
        id: 1,
        name: 'WhatsApp Vendas',
        channel_type: 'Channel::Whatsapp',
      },
      showAssignee: true,
      ...props,
    },
    global: {
      plugins: [
        store,
        criarI18n({
          ...conversaCanal,
          ...pessoaProxima,
          CHAT_LIST: { NO_MESSAGES: 'Sem mensagens' },
        }),
      ],
      stubs: { CustomerBadge: true },
      provide,
    },
  });

describe('CardDaConversa (#2202)', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    vi.setSystemTime(AGORA * 1000);
    etapa.value = null;
  });
  afterEach(() => vi.useRealTimers());

  it('três linhas: nome e hora, a prévia com a bolinha, e a espera em vermelho', () => {
    const wrapper = montar();
    expect(wrapper.find('[data-nome]').text()).toBe('Marina Costa');
    expect(wrapper.find('[data-hora]').text()).toBe('16:58');
    expect(wrapper.find('[data-nao-lidas]').text()).toBe('2');
    const sinal = wrapper.find('[data-sinal]');
    expect(sinal.text()).toBe('Esperando há 2 horas');
    expect(sinal.classes()).toContain('text-n-ruby-11');
  });

  it('sem nome e sem telefone: o e-mail; sem e-mail, o identificador (no texto e no leitor de tela)', () => {
    const comEmail = montar({
      currentContact: { email: 'cliente@exemplo.test' },
    });
    expect(comEmail.find('[data-nome]').text()).toBe('cliente@exemplo.test');
    expect(
      comEmail.find('[data-card-texto]').attributes('aria-label')
    ).toContain('cliente@exemplo.test');
    expect(comEmail.find('.i-lucide-user').exists()).toBe(true);
    const soId = montar({ currentContact: { identifier: 'id-externo-7' } });
    expect(soId.find('[data-nome]').text()).toBe('id-externo-7');
  });

  it('pessoa próxima (#4009): o selo dela toma o lugar do "Cliente", e o leitor de tela ouve', () => {
    const cliente = { name: 'Ana', contact_type: 'customer' };
    const proxima = montar({
      currentContact: { ...cliente, relacao: 'proxima' },
    });
    expect(proxima.find('[data-linha="3"] [data-selo-proxima]').text()).toBe(
      'Pessoa próxima'
    );
    expect(proxima.find('customer-badge-stub').exists()).toBe(false);
    expect(proxima.find('[data-card-texto]').attributes('aria-label')).toMatch(
      'Ana. Pessoa próxima.'
    );
    const outra = montar({ currentContact: cliente });
    expect(outra.find('[data-selo-proxima]').exists()).toBe(false);
    expect(outra.find('customer-badge-stub').exists()).toBe(true);
  });

  it('avatar de 36 px no celular e 40 no resto, por classe (sem medir a janela)', () => {
    const wrapper = montar();
    expect(wrapper.find('[data-avatar="36"]').classes()).toContain('md:hidden');
    expect(wrapper.find('[data-avatar="40"]').classes()).toEqual(
      expect.arrayContaining(['hidden', 'md:inline-flex'])
    );
  });

  it('etiqueta marcada para a lista: linha própria, fora do botão (#2996)', () => {
    const semEtiqueta = montar();
    expect(semEtiqueta.find('[data-etiquetas]').exists()).toBe(false);

    const wrapper = montar({ chat: chat({ labels: ['cobrança'] }) });
    const linha = wrapper.find('[data-etiquetas]');
    expect(linha.text()).toBe('cobrança');
    expect(linha.element.closest('button')).toBeNull();
  });

  it('grupo do WAHA: o leitor de tela também diz só o nome de quem falou (#3329)', () => {
    const wrapper = montar({
      chat: chat({
        messages: [
          {
            id: 1,
            message_type: 0,
            inbox_id: 31,
            content: '👥 *Ana Souza (123456789012345@lid)*\n\nBom dia',
            created_at: AGORA - 3600,
          },
        ],
      }),
    });
    const rotulo = wrapper.find('[data-card-texto]').attributes('aria-label');
    expect(rotulo).toContain('Ana Souza');
    expect(rotulo).not.toContain('@lid');
  });

  it('a prévia dentro do botão é span', () => {
    const wrapper = montar();
    expect(wrapper.find('[data-previa]').attributes('data-tag')).toBe('span');
  });

  it('contato que só tem o número: telefone legível no nome e ícone de pessoa no avatar', () => {
    const wrapper = montar({
      currentContact: { name: '5511955554444', phone_number: '+5511955554444' },
    });
    expect(wrapper.find('[data-nome]').text()).toBe('+55 11 95555-4444');
    expect(wrapper.find('.i-lucide-user').exists()).toBe(true);
  });

  it('nome gravado que é outro número: fica no nome, e o Avatar mostra o ícone de pessoa (#2255)', () => {
    const wrapper = montar({
      currentContact: {
        name: '+55 11 93333-2222',
        phone_number: '+5511955554444',
      },
    });
    expect(wrapper.find('[data-nome]').text()).toBe('+55 11 93333-2222');
    expect(wrapper.find('.i-lucide-user').exists()).toBe(true);
    expect(wrapper.find('.select-none').exists()).toBe(false);
  });

  it('raiz div.conversation e o mesmo contrato do card antigo (click e contextmenu)', async () => {
    const wrapper = montar({ isActiveChat: true });
    expect(wrapper.classes()).toEqual(
      expect.arrayContaining(['conversation', 'active'])
    );
    await wrapper.trigger('click');
    await wrapper.trigger('contextmenu');
    expect(wrapper.emitted('click')).toHaveLength(1);
    expect(wrapper.emitted('contextmenu')).toHaveLength(1);
  });

  it('frase única para o leitor de tela', () => {
    const rotulo = montar().find('[data-card-texto]').attributes('aria-label');
    expect(rotulo).toBe(
      'Marina Costa. Última mensagem: 16:58. Marina Costa escreveu: Quero fechar o seguro hoje. 2 mensagens novas. Esperando há 2 horas.'
    );
  });

  it('robô com o selo "IA" e "Gabriela, assistente de IA" para o leitor', () => {
    const wrapper = montar({
      chat: chat({
        unread_count: 0,
        waiting_since: 0,
        messages: [
          {
            id: 2,
            message_type: 1,
            sender_type: 'AgentBot',
            sender: { name: 'Gabriela', type: 'agent_bot' },
            content: 'Já aviso a equipe.',
          },
        ],
      }),
    });
    expect(wrapper.find('[data-prefixo]').text()).toBe('GabrielaIA:');
    expect(
      wrapper.find('[data-card-texto]').attributes('aria-label')
    ).toContain('Gabriela, assistente de IA, escreveu: Já aviso a equipe.');
  });

  it('chave desligada: o eco mostra quem estava atribuído quando chegou (#1941)', () => {
    agentes = {
      1: { id: 1, name: 'John', available_name: 'John' },
      9: { id: 9, name: 'Ana Lopes', available_name: 'Ana Lopes' },
    };
    const eco = autor =>
      chat({
        messages: [
          {
            id: 2,
            message_type: 1,
            sender_type: 'User',
            sender: { id: 1, name: 'John', type: 'user' },
            content_attributes: {
              external_echo: true,
              c2y_phone_author_id: autor,
            },
            content: 'Mensagem do aparelho',
          },
        ],
      });
    const prefixo = autor =>
      montar({ chat: eco(autor) })
        .find('[data-prefixo]')
        .text();
    expect(prefixo(9)).toBe('Ana:');
    expect(prefixo(1)).toBe('Você:');
    expect(prefixo(null)).toBe('Equipe:');
  });

  it('chave ligada: o eco identifica a origem sem mudar a atribuição da conversa', () => {
    ecoSemAutor = true;
    const conversa = chat({
      meta: { assignee: { id: 1, name: 'John' } },
      messages: [
        {
          id: 2,
          message_type: 1,
          sender_type: 'User',
          sender: { id: 1, name: 'John', type: 'user' },
          content_attributes: { external_echo: true, c2y_phone_author_id: 1 },
          content: 'Mensagem do aparelho',
        },
      ],
    });
    const antes = structuredClone(conversa);
    const wrapper = montar({ chat: conversa });
    expect(wrapper.find('[data-prefixo]').text()).toBe(
      'Enviado pelo WhatsApp:'
    );
    expect(
      wrapper.find('[data-card-texto]').attributes('aria-label')
    ).toContain('Enviado pelo WhatsApp: Mensagem do aparelho');
    expect(conversa).toEqual(antes);
    expect(conversa.meta.assignee).toEqual({ id: 1, name: 'John' });
  });

  it('a etapa é texto (não link) e fica numa peça que desce inteira', () => {
    etapa.value = {
      stage_name: 'Documentação pendente de assinatura',
      pipeline_name: 'Viagem',
      subjects_count: 1,
    };
    const wrapper = montar();
    const elemento = wrapper.find('[data-etapa]');
    expect(elemento.text()).toBe('Documentação pendente de assinatura');
    expect(elemento.element.tagName).toBe('SPAN');
    expect(elemento.classes()).toContain('whitespace-nowrap');
    expect(wrapper.find('[data-linha="3"]').classes()).toContain('flex-wrap');
  });

  it('o relógio recalcula a espera sem mudar a conversa', async () => {
    const wrapper = montar({ chat: chat({ waiting_since: AGORA - 14 * 60 }) });
    expect(wrapper.find('[data-sinal]').attributes('data-faixa')).toBe('calma');
    await vi.advanceTimersByTimeAsync(60000);
    expect(wrapper.find('[data-sinal]').attributes('data-faixa')).toBe(
      'atencao'
    );
  });

  it('âmbar: 11 no fundo da lista; 12 no item aberto, para passar no AA (medido: 4,30 com o 11)', () => {
    const espera = chat({ waiting_since: AGORA - 40 * 60 });
    const normal = montar({ chat: espera }).find('[data-sinal]');
    expect(normal.classes()).toContain('text-n-amber-11');
    const aberto = montar({ chat: espera, isActiveChat: true }).find(
      '[data-sinal]'
    );
    expect(aberto.classes()).toContain('text-n-amber-12');
    expect(aberto.classes()).not.toContain('text-n-amber-11');
  });

  describe('fixada e os pontinhos (#3363)', () => {
    const rotulo = wrapper =>
      wrapper.find('[data-card-texto]').attributes('aria-label');

    it('o alfinete, e a palavra no começo da frase do leitor de tela, só na fixada', () => {
      const fixada = montar({ fixada: true });
      expect(fixada.find('[data-alfinete]').attributes('title')).toBe(
        t('LISTA_DE_CONVERSAS.FIXAR.SELO')
      );
      expect(rotulo(fixada)).toBe(
        `${t('LISTA_DE_CONVERSAS.FIXAR.SELO')}. ${rotulo(montar())}`
      );
      expect(montar().find('[data-alfinete]').exists()).toBe(false);
    });

    it('os pontinhos pedem o menu sem abrir a conversa, e dizem de quem é', async () => {
      const wrapper = montar();
      const pontinhos = wrapper.find('[data-opcoes]');
      expect(pontinhos.attributes('aria-label')).toContain('Marina Costa');
      expect(pontinhos.attributes('aria-expanded')).toBe('false');

      await pontinhos.trigger('click');

      expect(wrapper.emitted('opcoes')).toEqual([[0, 0]]);
      expect(wrapper.emitted('click')).toBeUndefined();
      await wrapper.setProps({ menuAberto: true });
      expect(pontinhos.attributes('aria-expanded')).toBe('true');
    });
  });

  describe('no resultado da busca (#2211)', () => {
    it('sem a caixa de seleção, mesmo marcada', () => {
      const naLista = montar({ selected: true });
      expect(naLista.find('input[type="checkbox"]').exists()).toBe(true);
      const naBusca = montar({ selected: true }, { cardNaBusca: true });
      expect(naBusca.find('input[type="checkbox"]').exists()).toBe(false);
    });

    it('o card é um botão nativo (Tab chega, Enter e Espaço abrem) e o clique dele abre a conversa', async () => {
      const wrapper = montar(
        {},
        { cardNaBusca: true },
        { attachTo: document.body }
      );
      const botao = wrapper.find('[data-card-texto]');
      // Na ordem do Tab: botão habilitado, sem tabindex negativo, nada escondido em volta.
      expect(botao.element.disabled).toBe(false);
      expect(botao.element.closest('[aria-hidden="true"], [inert]')).toBeNull();
      botao.element.focus();
      expect(document.activeElement).toBe(botao.element);
      // Enter e Espaço num <button> o navegador transforma em clique (o jsdom não simula essa
      // ativação; a jornada da demo aperta Tab e Enter de verdade).
      expect(botao.element.tagName).toBe('BUTTON');
      expect(botao.attributes('type')).toBe('button');
      expect(botao.attributes('tabindex')).toBeUndefined();
      await botao.trigger('click');
      expect(wrapper.emitted('click')).toHaveLength(1);
    });
  });
});
