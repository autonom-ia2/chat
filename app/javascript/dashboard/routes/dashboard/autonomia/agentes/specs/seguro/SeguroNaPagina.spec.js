import { computed } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import SeguroNaPagina from '../../components/seguro/SeguroNaPagina.vue';

withFullI18n('pt_BR');

const store = vi.hoisted(() => ({ dispatch: vi.fn(), papeis: [] }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => store,
  useMapGetter: nome =>
    computed(() =>
      nome === 'getCurrentAccountId'
        ? 1
        : { accounts: [{ id: 1, permissions: store.papeis }] }
    ),
}));
const alerta = vi.hoisted(() => vi.fn());
vi.mock('dashboard/composables', () => ({ useAlert: alerta }));
const push = vi.hoisted(() => vi.fn());
vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));
const meta = vi.hoisted(() => ({ bloqueada: false }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    isMetaInboxCreationDisabled: computed(() => meta.bloqueada),
  }),
}));
const canaisApi = vi.hoisted(() => ({ ondeAtende: vi.fn() }));
vi.mock('dashboard/api/autonomia/channels', () => ({ default: canaisApi }));
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    name: 'Dialog',
    props: ['title', 'description'],
    emits: ['close'],
    data: () => ({ aberto: false }),
    methods: {
      open() {
        this.aberto = true;
      },
      close() {
        this.aberto = false;
        this.$emit('close');
      },
    },
    template:
      '<div v-if="aberto" data-dialogo><h2>{{ title }}</h2><p>{{ description }}</p><slot /><slot name="footer" /></div>',
  },
}));

const OFICIAL = { id: 5, nome: 'WhatsApp da corretora' };
const SITE = {
  inbox_id: 6,
  name: 'Chat do site',
  occupied_by: { kind: 'agent', agent_id: 7, agent_name: 'Clara' },
};
const WHATS = {
  inbox_id: 5,
  name: 'WhatsApp da corretora',
  occupied_by: null,
};
const DA_BIA = {
  ...WHATS,
  occupied_by: { kind: 'agent', agent_id: 9, agent_name: 'Bia', caixas: 1 },
};

const montar = ({ seguro = {}, ...props } = {}) =>
  mount(SeguroNaPagina, {
    props: {
      nome: 'Clara',
      podeGerenciar: true,
      trocaDireta: true,
      canais: [WHATS, SITE],
      atuais: [SITE],
      agente: {
        id: 7,
        config: { response_window: 'business_hours' },
        seguro_do_cliente: {
          ligado: true,
          tem_seguros: true,
          oficiais: [OFICIAL],
          do_celular: false,
          atende_no: null,
          ...seguro,
        },
      },
      ...props,
    },
  });

describe('SeguroNaPagina', () => {
  beforeEach(() => {
    store.dispatch.mockReset().mockResolvedValue({});
    store.papeis = ['administrator'];
    canaisApi.ondeAtende.mockReset().mockResolvedValue({});
    alerta.mockReset();
    push.mockReset();
    meta.bloqueada = false;
  });

  it('sem a opção na conta, não aparece', () => {
    const tela = montar({ agente: { id: 7, config: {} } });
    expect(tela.find('[data-opcao-seguro]').exists()).toBe(false);
  });

  it('liga na hora e grava só a opção', async () => {
    store.dispatch.mockReturnValue(new Promise(() => {}));
    const tela = montar({ seguro: { ligado: false } });
    await tela.get('[role="switch"]').trigger('click');
    expect(tela.get('[role="switch"]').attributes('aria-checked')).toBe('true');
    expect(store.dispatch).toHaveBeenCalledWith('autonomiaAgents/update', {
      id: 7,
      config: { responde_sobre_o_seguro: true },
    });
  });

  it('não salvou: o interruptor volta e a tela diz', async () => {
    store.dispatch.mockRejectedValue(new Error('500'));
    const tela = montar({ seguro: { ligado: false } });
    await tela.get('[role="switch"]').trigger('click');
    await flushPromises();
    expect(tela.get('[role="switch"]').attributes('aria-checked')).toBe(
      'false'
    );
    expect(alerta).toHaveBeenCalledWith('Não deu para salvar. Tente de novo.');
  });

  it('coloca no WhatsApp oficial livre com uma confirmação', async () => {
    const tela = montar();
    await tela.get('[data-resolver]').trigger('click');
    expect(tela.get('[data-dialogo] h2').text()).toBe(
      'Colocar Clara no WhatsApp da corretora?'
    );
    expect(tela.get('[data-dialogo] p').text()).toBe(
      'Clara passa a atender lá e sai do Chat do site, que volta para a sua equipe.'
    );
    await tela.get('[data-confirmar]').trigger('click');
    await flushPromises();
    expect(canaisApi.ondeAtende).toHaveBeenCalledWith(7, {
      primeiroInboxId: 5,
      areaInboxIds: null,
      responseWindow: 'business_hours',
    });
    expect(tela.emitted('mudouOnde')).toHaveLength(1);
    expect(tela.find('[data-dialogo]').exists()).toBe(false);
  });

  it('com outro agente lá, diz quem sai e avisa que ele fica sem canal', async () => {
    const tela = montar({ canais: [DA_BIA, SITE] });
    await tela.get('[data-resolver]').trigger('click');
    const dialogo = tela.get('[data-dialogo]');
    expect(dialogo.get('h2').text()).toBe('Colocar Clara no lugar de Bia?');
    expect(dialogo.text()).toContain(
      'Bia para de atender no WhatsApp da corretora, e as conversas abertas lá voltam para a sua equipe. Clara sai do Chat do site.'
    );
    expect(dialogo.get('[data-extra]').text()).toContain('Bia');
    expect(dialogo.get('[data-confirmar]').text()).toBe('Trocar para Clara');
  });

  it('não deu para trocar: fica no diálogo, com tentar de novo', async () => {
    canaisApi.ondeAtende.mockRejectedValue(new Error('500'));
    const tela = montar();
    await tela.get('[data-resolver]').trigger('click');
    await tela.get('[data-confirmar]').trigger('click');
    await flushPromises();
    expect(tela.get('[data-dialogo] [data-erro]').text()).toContain(
      'Não deu para colocar Clara no WhatsApp da corretora.'
    );
    expect(tela.emitted('mudouOnde')).toBeUndefined();
  });

  it('sem um canal certo para trocar direto, abre a gaveta de sempre', async () => {
    const doisOficiais = montar({
      seguro: { oficiais: [OFICIAL, { id: 8, nome: 'Filial' }] },
      canais: [WHATS, { inbox_id: 8, name: 'Filial', occupied_by: null }],
    });
    expect(doisOficiais.get('[data-resolver]').text()).toBe('Escolher o canal');
    await doisOficiais.get('[data-resolver]').trigger('click');
    expect(doisOficiais.emitted('escolherCanal')).toHaveLength(1);

    const casos = [
      { trocaDireta: false },
      { canais: [{ ...WHATS, occupied_by: { kind: 'external' } }] },
      { canais: [{ ...WHATS, alcanca: false }] },
    ];
    await Promise.all(
      casos.map(async caso => {
        const tela = montar(caso);
        await tela.get('[data-resolver]').trigger('click');
        expect(tela.emitted('escolherCanal')).toHaveLength(1);
        expect(tela.find('[data-dialogo]').exists()).toBe(false);
      })
    );
  });

  it('leva a trazer os seguros e a conectar o WhatsApp oficial', async () => {
    const semSeguros = montar({ seguro: { tem_seguros: false } });
    await semSeguros.get('[data-resolver]').trigger('click');
    expect(push).toHaveBeenLastCalledWith({ name: 'relacionamentos_trazer' });

    const semOficial = montar({ seguro: { oficiais: [] } });
    await semOficial.get('[data-resolver]').trigger('click');
    expect(push).toHaveBeenLastCalledWith({
      name: 'settings_inboxes_page_channel',
      params: { sub_page: 'whatsapp' },
      query: { provider: 'whatsapp' },
    });

    meta.bloqueada = true;
    await montar({ seguro: { oficiais: [] } })
      .get('[data-resolver]')
      .trigger('click');
    expect(push.mock.lastCall[0].query).toEqual({
      provider: 'whatsapp_manual',
    });
  });

  it('quem cuida dos agentes sem poder trazer a carteira não vê o botão', () => {
    store.papeis = ['autonomia_manage'];
    const tela = montar({ seguro: { tem_seguros: false } });
    expect(tela.find('[data-resolver]').exists()).toBe(false);
    expect(tela.get('[data-frase]').text()).toContain(
      'Quem administra a conta resolve.'
    );
  });
});
