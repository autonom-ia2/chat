import { computed } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import {
  guardarVoltaAoGuia,
  veioDoGuia,
} from 'dashboard/routes/dashboard/settings/inbox/canais/conectar/fimDaJornada';
import { guardarVolta, lerVolta } from '../../utils/voltaAoAgente';
import SeguroNaPagina from '../../components/seguro/SeguroNaPagina.vue';

withFullI18n('pt_BR');

const store = vi.hoisted(() => ({
  dispatch: vi.fn(),
  papeis: [],
  caixas: [],
}));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => store,
  useMapGetter: nome =>
    computed(
      () =>
        ({
          getCurrentAccountId: 1,
          'inboxes/getInboxes': store.caixas,
        })[nome] ?? { accounts: [{ id: 1, permissions: store.papeis }] }
    ),
}));
const alerta = vi.hoisted(() => vi.fn());
vi.mock('dashboard/composables', () => ({ useAlert: alerta }));
const push = vi.hoisted(() => vi.fn());
const rota = vi.hoisted(() => ({ query: {}, replace: vi.fn() }));
vi.mock('vue-router', () => ({
  useRouter: () => ({ push, replace: rota.replace }),
  useRoute: () => rota,
}));
const canaisApi = vi.hoisted(() => ({ ondeAtende: vi.fn() }));
vi.mock('dashboard/api/autonomia/channels', () => ({ default: canaisApi }));
const jornada = vi.hoisted(() => ({ canaisOcupados: vi.fn() }));
vi.mock('dashboard/api/autonomia/jornada', () => ({ default: jornada }));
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

const CORRETORA = { id: 5, nome: 'WhatsApp da corretora', canal: 'whatsapp' };
const NO_SITE = { id: 6, nome: 'Chat do site', canal: 'site' };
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
        name: 'Clara',
        config: { response_window: 'business_hours' },
        seguro_do_cliente: {
          ligado: true,
          tem_seguros: true,
          canais: [CORRETORA],
          atende_em: [],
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
    window.sessionStorage.clear();
    rota.query = {};
    rota.replace.mockReset();
    jornada.canaisOcupados
      .mockReset()
      .mockResolvedValue({ data: { payload: [WHATS, SITE] } });
    canaisApi.ondeAtende.mockReset().mockResolvedValue({});
    alerta.mockReset();
    push.mockReset();
    store.caixas = [];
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

  it('coloca no WhatsApp livre com uma confirmação', async () => {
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

  it('o WhatsApp vem primeiro; sem ele, o único canal em que ela funciona', async () => {
    const livre = { ...SITE, occupied_by: null };
    const doisTipos = montar({
      seguro: { canais: [CORRETORA, NO_SITE] },
      canais: [WHATS, livre],
      atuais: [],
    });
    expect(doisTipos.get('[data-resolver]').text()).toBe(
      'Colocar no WhatsApp da corretora'
    );

    const soOSite = montar({
      seguro: { canais: [NO_SITE] },
      canais: [livre],
      atuais: [],
    });
    expect(soOSite.get('[data-passo] p').text()).toBe(
      'Falta escolher onde Clara atende.'
    );
    await soOSite.get('[data-resolver]').trigger('click');
    expect(soOSite.get('[data-dialogo] h2').text()).toBe(
      'Colocar Clara no Chat do site?'
    );
    expect(soOSite.get('[data-confirmar]').text()).toBe('Colocar Clara');
  });

  it('com outro agente lá, diz quem sai e avisa que ele fica sem canal', async () => {
    const tela = montar({ canais: [DA_BIA, SITE] });
    await tela.get('[data-resolver]').trigger('click');
    const dialogo = tela.get('[data-dialogo]');
    expect(dialogo.get('h2').text()).toBe('Colocar Clara no lugar de Bia?');
    expect(dialogo.text()).toContain(
      'Bia para de atender no WhatsApp da corretora, e as conversas abertas lá voltam para a sua equipe. Clara sai do Chat do site.'
    );
    expect(dialogo.get('[data-extra]').text()).toBe(
      'Bia não tem outro canal e fica sem atender até você escolher um.'
    );
    expect(dialogo.get('[data-confirmar]').text()).toBe('Trocar para Clara');
  });

  it('quem atende no canal mudou com a janela aberta: confirma de novo, com o nome certo', async () => {
    jornada.canaisOcupados.mockResolvedValue({
      data: { payload: [DA_BIA, SITE] },
    });
    const tela = montar();
    await tela.get('[data-resolver]').trigger('click');
    await tela.get('[data-confirmar]').trigger('click');
    await flushPromises();
    expect(canaisApi.ondeAtende).not.toHaveBeenCalled();
    expect(tela.get('[data-dialogo] h2').text()).toBe(
      'Colocar Clara no lugar de Bia?'
    );

    await tela.get('[data-confirmar]').trigger('click');
    await flushPromises();
    expect(canaisApi.ondeAtende).toHaveBeenCalledTimes(1);
    expect(tela.find('[data-dialogo]').exists()).toBe(false);
  });

  it('falhou e, ao tentar de novo, quem atende é outro: volta a pedir a confirmação', async () => {
    canaisApi.ondeAtende.mockRejectedValueOnce(new Error('500'));
    const tela = montar();
    await tela.get('[data-resolver]').trigger('click');
    await tela.get('[data-confirmar]').trigger('click');
    await flushPromises();
    jornada.canaisOcupados.mockResolvedValue({
      data: { payload: [DA_BIA, SITE] },
    });
    await tela.get('[data-erro] button').trigger('click');
    await flushPromises();
    expect(canaisApi.ondeAtende).toHaveBeenCalledTimes(1);
    expect(tela.find('[data-erro]').exists()).toBe(false);
    expect(tela.get('[data-confirmar]').text()).toBe('Trocar para Clara');
  });

  it('o canal ficou com o robô de outro sistema: fecha e abre a gaveta de sempre', async () => {
    jornada.canaisOcupados.mockResolvedValue({
      data: { payload: [{ ...WHATS, occupied_by: { kind: 'external' } }] },
    });
    const tela = montar();
    await tela.get('[data-resolver]').trigger('click');
    await tela.get('[data-confirmar]').trigger('click');
    await flushPromises();
    expect(canaisApi.ondeAtende).not.toHaveBeenCalled();
    expect(tela.find('[data-dialogo]').exists()).toBe(false);
    expect(tela.emitted('escolherCanal')).toHaveLength(1);
    expect(tela.emitted('mudouOnde')).toBeUndefined();
  });

  it('de volta da jornada: abre na opção uma vez e esquece a volta', async () => {
    guardarVolta({ conta: 1, passo: 'seguros', id: 7, nome: 'Clara' });
    rota.query = { opcao: 'seguro', outra: 'x' };
    montar();
    await flushPromises();
    expect(rota.replace).toHaveBeenCalledWith({ query: { outra: 'x' } });
    expect(lerVolta({ conta: 1, passo: 'seguros' })).toBeNull();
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
    const doisWhatsapp = montar({
      seguro: {
        canais: [CORRETORA, { id: 8, nome: 'Filial', canal: 'whatsapp' }],
      },
      canais: [WHATS, { inbox_id: 8, name: 'Filial', occupied_by: null }],
    });
    expect(doisWhatsapp.get('[data-resolver]').text()).toBe(
      'Escolher outro canal'
    );
    await doisWhatsapp.get('[data-resolver]').trigger('click');
    expect(doisWhatsapp.emitted('escolherCanal')).toHaveLength(1);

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

  it('leva a trazer os seguros e a conectar o WhatsApp', async () => {
    const semSeguros = montar({ seguro: { tem_seguros: false } });
    await semSeguros.get('[data-resolver]').trigger('click');
    expect(push).toHaveBeenLastCalledWith({ name: 'relacionamentos_trazer' });
    expect(lerVolta({ conta: 1, passo: 'seguros' })).toEqual({
      id: 7,
      nome: 'Clara',
    });

    const semWhatsapp = montar({ seguro: { canais: [] } });
    await semWhatsapp.get('[data-resolver]').trigger('click');
    expect(push).toHaveBeenLastCalledWith({
      name: 'settings_inbox_new',
      query: { de: 'agente' },
    });
  });

  it('tinha desistido de conectar pelos Primeiros passos: o fim da jornada não é mais lá', async () => {
    guardarVoltaAoGuia(1);
    const semWhatsapp = montar({ seguro: { canais: [] } });
    await semWhatsapp.get('[data-resolver]').trigger('click');
    expect(veioDoGuia(1)).toBe(false);
  });

  it('no WhatsApp desconectado, não diz que está ligada e leva à conexão dele', async () => {
    const atendendo = { seguro: { atende_em: [CORRETORA] }, atuais: [WHATS] };
    expect(montar(atendendo).get('[data-frase]').text()).toBe(
      'Ligado no WhatsApp da corretora.'
    );

    store.caixas = [
      {
        id: 5,
        channel_type: 'Channel::Api',
        waha_provider: true,
        waha_desconectada: true,
      },
    ];
    const doCelular = montar(atendendo);
    expect(doCelular.get('[data-frase]').text()).toBe(
      'Ainda não está funcionando.'
    );
    await doCelular.get('[data-resolver]').trigger('click');
    expect(push).toHaveBeenLastCalledWith({
      name: 'settings_inbox_show',
      params: { inboxId: 5, tab: 'connection' },
      query: { de: 'agente' },
    });
    expect(lerVolta({ conta: 1, passo: 'conectar' })).toEqual({
      id: 7,
      nome: 'Clara',
    });

    store.caixas = [
      {
        id: 5,
        channel_type: 'Channel::Whatsapp',
        reauthorization_required: true,
      },
    ];
    await montar(atendendo).get('[data-resolver]').trigger('click');
    expect(push.mock.lastCall[0].params).toEqual({ inboxId: 5 });
  });

  it('acabou de conectar o WhatsApp: a confirmação de colocar o agente nele já vem aberta, uma vez', async () => {
    rota.query = { opcao: 'seguro', conectou: '5' };
    const tela = montar({ canais: [] });
    await flushPromises();
    expect(tela.find('[data-dialogo]').exists()).toBe(false);
    await tela.setProps({ canais: [WHATS, SITE] });
    await flushPromises();
    expect(tela.get('[data-dialogo] h2').text()).toBe(
      'Colocar Clara no WhatsApp da corretora?'
    );
    expect(rota.replace).toHaveBeenCalledWith({ query: {} });
  });

  it('o agente já está no WhatsApp conectado: tirá-lo de lá depois não abre a confirmação do nada', async () => {
    rota.query = { opcao: 'seguro', conectou: '5' };
    const tela = montar({ seguro: { atende_em: [CORRETORA] } });
    await flushPromises();
    await tela.setProps({
      agente: {
        ...tela.props('agente'),
        seguro_do_cliente: {
          ...tela.props('agente').seguro_do_cliente,
          atende_em: [],
        },
      },
      canais: [{ ...WHATS }, SITE],
    });
    await flushPromises();
    expect(tela.get('[data-resolver]').text()).toBe(
      'Colocar no WhatsApp da corretora'
    );
    expect(tela.find('[data-dialogo]').exists()).toBe(false);
  });

  it('de volta sem ter conectado, ou de trazer os seguros, nada abre sozinho', async () => {
    rota.query = { opcao: 'seguro' };
    const tela = montar();
    await flushPromises();
    expect(tela.find('[data-dialogo]').exists()).toBe(false);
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
