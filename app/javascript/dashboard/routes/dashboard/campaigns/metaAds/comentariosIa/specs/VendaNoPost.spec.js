import { flushPromises, mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import ptBR from 'dashboard/i18n/locale/pt_BR/metaAdsComentariosIa.json';
import ComentariosIaAPI from 'dashboard/api/comentariosIa';
import VendasNoDirectAPI from 'dashboard/api/vendasNoDirect';
import CuidarComentarios from '../CuidarComentarios.vue';
import PedidoDeAviso from '../venda/PedidoDeAviso.vue';
import { PRAZO_DA_CHAMADA_MS } from '../comPrazo';
import { painelDoCuidado } from './painelDoCuidado';

// Vender na conversa (#4010): a jornada da dona no post, do "O que você vende?" até quem quer comprar.
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/api/seusPosts', () => ({
  default: { reply: vi.fn(), hide: vi.fn() },
}));
vi.mock('dashboard/api/comentariosIa', () => ({
  default: {
    getCuidado: vi.fn(),
    saveCuidado: vi.fn(),
    previa: vi.fn(),
    rascunho: vi.fn(),
    promessa: vi.fn(),
    vender: vi.fn(),
    pararDeVender: vi.fn(),
    exemploDaVenda: vi.fn(),
  },
}));
vi.mock('dashboard/api/vendasNoDirect', () => ({
  default: {
    getAvisos: vi.fn(),
    saveAvisos: vi.fn(),
    marcarChamada: vi.fn(),
    marcarVisto: vi.fn(),
    porDeVolta: vi.fn(),
    tirarDoDirect: vi.fn(),
  },
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
    isCloudFeatureEnabled: () => false,
  }),
}));
const push = vi.fn();
const rota = { path: '/cuidar', params: {}, query: {} };
vi.mock('vue-router', () => ({
  useRouter: () => ({
    push,
    replace: vi.fn(),
    resolve: ({ path, query }) => ({
      fullPath: `${path}?${new URLSearchParams(query)}`,
    }),
  }),
  useRoute: () => rota,
}));
vi.mock('dashboard/composables/useCanManage', () => ({
  usePermissionGranted: () => ({ __v_isRef: true, value: true }),
}));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin: { __v_isRef: true, value: true } }),
}));
vi.mock('dashboard/composables/store', async importOriginal => ({
  ...(await importOriginal()),
  useMapGetter: nome => {
    if (nome === 'inboxes/getInbox') return { value: () => undefined };
    if (nome === 'globalConfig/get') return { value: {} };
    return { value: undefined };
  },
}));
vi.mock(
  'dashboard/routes/dashboard/autonomia/agentes/composables/usePermissoesDaJornada',
  () => ({
    usePermissoesDaJornada: () => ({
      podeConectarCanal: { __v_isRef: true, value: true },
    }),
  })
);
vi.mock('dashboard/composables/useFacebookPageConnect', () => ({
  useFacebookPageConnect: () => ({ preloadSdk: vi.fn(), login: vi.fn() }),
}));

const target = { kind: 'post', id: '1790', perfil: 'instagram-7' };
const TEXTO = 'Mentoria, R$ 497, acme.com/m';
const PRONTA = 'Oi! Aqui está: https://acme.com/e';
const venda = (extra = {}) => ({
  available: true,
  sells_text: '',
  selling_since: null,
  broken_link: false,
  entry: { action: 'cria', name: 'Ana' },
  attendant: null,
  last_text: '',
  direct_stopped: false,
  waiting: [],
  wanted: 0,
  ...extra,
});
const vendendo = (extra = {}) =>
  venda({
    sells_text: TEXTO,
    selling_since: '2026-12-24T10:00:00Z',
    entry: { action: 'usa', name: 'Ana' },
    attendant: { id: 3, name: 'Ana', only_welcomes: false },
    ...extra,
  });
const ligado = (sale, extra = {}) =>
  painelDoCuidado({
    care: 'on',
    care_id: 55,
    modes: ['comment', 'private'],
    message: PRONTA,
    para_quem: 'Quem pedir',
    sale,
    ...extra,
  });
const avisos = (extra = {}) => ({
  wants: true,
  price: true,
  direct_stopped: true,
  phone: null,
  no_phone: false,
  whatsapp: true,
  device: false,
  ...extra,
});
const AVISADA = avisos({ phone: '+5511987654321' });
const MARI = {
  id: 90,
  sale_id: 12,
  kind: 'wants',
  name: 'Mari',
  said: 'quero sim!',
  at: new Date(Date.now() - 120000).toISOString(),
  phone: '+5511988881234',
  best_time: 'à noite',
  direct_open: true,
  conversation_path: '/app/accounts/1/conversations/90',
  comment: null,
};

// O que está à vista. O teste troca para false o que ficou abaixo da dobra.
const dobra = { aVista: true, observadores: [] };
vi.stubGlobal(
  'IntersectionObserver',
  class {
    constructor(contar) {
      this.contar = contar;
    }

    observe() {
      this.avisar = () =>
        this.contar([{ isIntersecting: dobra.aVista, time: 1 }]);
      dobra.observadores.push(this);
      this.avisar();
    }

    disconnect() {
      this.avisar = () => {};
    }
  }
);

const montadas = [];
const montar = async (data, { lidos = AVISADA, ...props } = {}) => {
  ComentariosIaAPI.getCuidado.mockResolvedValue({ data });
  VendasNoDirectAPI.getAvisos.mockResolvedValue({ data: lidos });
  const wrapper = mount(CuidarComentarios, {
    props: { target, canManage: true, instagramInboxId: 8, ...props },
    global: {
      plugins: [
        createI18n({
          legacy: false,
          locale: 'pt_BR',
          messages: { pt_BR: ptBR },
        }),
      ],
      stubs: { teleport: true },
    },
  });
  montadas.push(wrapper);
  await flushPromises();
  return wrapper;
};
const topo = wrapper => wrapper.find('[data-heroi]').text();
const recado = wrapper => wrapper.find('[data-ia-recado]');
const tocar = async (wrapper, seletor) => {
  await wrapper.find(seletor).trigger('click');
  await flushPromises();
};
const escrever = async (wrapper, texto) => {
  const campo = wrapper.find('[data-venda-texto]');
  await campo.setValue(texto);
  await campo.trigger('blur');
  await flushPromises();
};
const falhou = (status, error) =>
  Object.assign(new Error('x'), {
    response: status ? { status, data: { error } } : undefined,
  });

HTMLDialogElement.prototype.showModal = vi.fn();
HTMLDialogElement.prototype.close = vi.fn();

describe('vender na conversa (#4010)', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    rota.query = {};
    Object.assign(dobra, { aVista: true, observadores: [] });
    window.sessionStorage.clear();
    VendasNoDirectAPI.marcarVisto.mockResolvedValue({});
    ComentariosIaAPI.rascunho.mockResolvedValue({
      data: { status: 'ready', message: PRONTA },
    });
    ComentariosIaAPI.promessa.mockResolvedValue({ data: { promises: false } });
    ComentariosIaAPI.exemploDaVenda.mockResolvedValue({
      data: {
        status: 'ready',
        person: 'quanto é?',
        reply: 'R$ 497, por aqui: acme.com/m',
        broken_link: false,
      },
    });
    VendasNoDirectAPI.marcarChamada.mockResolvedValue({ data: {} });
  });
  afterEach(() => {
    montadas.splice(0).forEach(wrapper => wrapper.unmount());
    vi.useRealTimers();
  });

  it('sem a venda na conta, desligado abre os passos de sempre', async () => {
    const wrapper = await montar(painelDoCuidado());

    expect(wrapper.find('[data-ia-dono]').exists()).toBe(true);
    expect(wrapper.find('[data-venda-vender]').exists()).toBe(false);
    expect(VendasNoDirectAPI.getAvisos).not.toHaveBeenCalled();
  });

  it('um campo e um botão: escreveu, viu o exemplo, começou, e a tela pergunta onde avisar', async () => {
    const wrapper = await montar(painelDoCuidado({ sale: venda() }), {
      lidos: avisos(),
    });
    expect(topo(wrapper)).toContain('O que você vende?');
    expect(wrapper.find('[data-venda-comecar]').text()).toBe(
      'Começar a responder'
    );
    expect(wrapper.find('[data-venda-no-direct]').exists()).toBe(false);

    await escrever(wrapper, TEXTO);
    expect(wrapper.find('[data-venda-comecar]').text()).toBe(
      'Começar a vender'
    );
    expect(wrapper.find('[data-venda-no-direct]').text()).toBe(
      'Ana também vai responder quem escrever no seu Direct.'
    );
    expect(wrapper.find('[data-venda-resposta]').text()).toBe(
      'R$ 497, por aqui: acme.com/m'
    );

    ComentariosIaAPI.vender.mockResolvedValue({ data: ligado(vendendo()) });
    await tocar(wrapper, '[data-venda-comecar]');

    expect(ComentariosIaAPI.vender).toHaveBeenCalledWith(
      target,
      expect.objectContaining({
        texto: TEXTO,
        entry: { action: 'cria', name: 'Ana' },
        cuidado: expect.objectContaining({
          message: PRONTA,
          quem: { modes: ['comment', 'private'], agent_id: null },
          entrega: { delivery: 'direct', button: null },
        }),
      })
    );
    expect(topo(wrapper)).toContain('Ana já está cuidando');
    expect(wrapper.find('[data-venda-pedido-de-aviso]').exists()).toBe(true);
  });

  it('sem nada escrito, só começa a responder', async () => {
    const wrapper = await montar(painelDoCuidado({ sale: venda() }));
    ComentariosIaAPI.saveCuidado.mockResolvedValue({ data: ligado(venda()) });
    await tocar(wrapper, '[data-venda-comecar]');

    expect(ComentariosIaAPI.vender).not.toHaveBeenCalled();
    expect(ComentariosIaAPI.saveCuidado).toHaveBeenCalledWith(
      target,
      expect.objectContaining({ message: PRONTA, status: 'on' })
    );
    expect(wrapper.find('[data-venda-convite]').text()).toContain(
      'Quer vender por aqui?'
    );
  });

  it('o post promete um material que falta: o passo dele abre, e o fim já começa a vender', async () => {
    ComentariosIaAPI.rascunho.mockResolvedValue({
      data: { status: 'ready', message: 'Oi! Aqui está o e-book.' },
    });
    ComentariosIaAPI.promessa.mockResolvedValue({ data: { promises: true } });
    ComentariosIaAPI.previa.mockResolvedValue({
      data: { recebe: { sample: true }, nao: null },
    });
    const wrapper = await montar(
      painelDoCuidado({ sale: venda({ last_text: TEXTO }) })
    );
    await tocar(wrapper, '[data-venda-comecar]');
    expect(wrapper.find('[data-ia-dono-message]').element.value).toBe(
      'Oi! Aqui está o e-book.'
    );

    await wrapper.find('[data-ia-dono-message]').setValue(PRONTA);
    await tocar(wrapper, '[data-ia-dono-next]');
    expect(wrapper.find('[data-ia-dono-start]').text()).toContain(
      'Começar a vender'
    );
    ComentariosIaAPI.vender.mockResolvedValue({ data: ligado(vendendo()) });
    await tocar(wrapper, '[data-ia-dono-start]');

    expect(ComentariosIaAPI.vender.mock.lastCall[1]).toMatchObject({
      texto: TEXTO,
      cuidado: { message: PRONTA },
    });
    expect(recado(wrapper).text()).toBe(
      'Pronto. Ana já está vendendo por aqui.'
    );
  });

  it('"Mudar a primeira mensagem" guarda só na tela e volta ao campo', async () => {
    ComentariosIaAPI.previa.mockResolvedValue({
      data: { recebe: { sample: true }, nao: null },
    });
    const wrapper = await montar(
      painelDoCuidado({ sale: venda({ last_text: TEXTO }) })
    );
    await tocar(wrapper, '[data-venda-mudar-primeira]');
    await wrapper.find('[data-ia-dono-message]').setValue('Outra mensagem');
    await tocar(wrapper, '[data-ia-dono-next]');
    expect(wrapper.find('[data-ia-dono-start]').text()).toContain('Guardar');
    await tocar(wrapper, '[data-ia-dono-start]');

    expect(ComentariosIaAPI.saveCuidado).not.toHaveBeenCalled();
    expect(wrapper.find('[data-venda-texto]').element.value).toBe(TEXTO);
    ComentariosIaAPI.vender.mockResolvedValue({ data: ligado(vendendo()) });
    await tocar(wrapper, '[data-venda-comecar]');
    expect(ComentariosIaAPI.vender.mock.lastCall[1].cuidado.message).toBe(
      'Outra mensagem'
    );
  });

  it('a falha nossa fica com o servidor, e a tela conta quando começou', async () => {
    vi.useFakeTimers();
    const wrapper = await montar(
      painelDoCuidado({ sale: venda({ last_text: TEXTO }) })
    );
    ComentariosIaAPI.vender
      .mockRejectedValueOnce(falhou(503))
      .mockResolvedValueOnce({ data: { trying: true } });
    await tocar(wrapper, '[data-venda-comecar]');

    expect(ComentariosIaAPI.vender.mock.lastCall[1].depois).toBe(true);
    expect(wrapper.find('[data-venda-aviso]').text()).toContain(
      'Estamos começando. Pode fechar esta tela.'
    );
    expect(wrapper.find('[data-venda-comecar]').exists()).toBe(false);

    ComentariosIaAPI.getCuidado.mockResolvedValue({ data: ligado(vendendo()) });
    await vi.advanceTimersByTimeAsync(16000);
    await flushPromises();
    expect(wrapper.find('[data-venda-vender]').exists()).toBe(false);
    expect(recado(wrapper).text()).toContain('já está vendendo');
  });

  it('o servidor parou de tentar: a tela diz, com o texto dela e o botão que tenta de novo', async () => {
    vi.useFakeTimers();
    const wrapper = await montar(
      painelDoCuidado({ sale: venda({ last_text: TEXTO }) })
    );
    ComentariosIaAPI.vender
      .mockRejectedValueOnce(falhou(503))
      .mockResolvedValueOnce({ data: { trying: true } });
    await tocar(wrapper, '[data-venda-comecar]');
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painelDoCuidado({
        sale: venda({
          request: { status: 'failed', error: 'try_again', sells_text: TEXTO },
        }),
      }),
    });
    await vi.advanceTimersByTimeAsync(16000);
    await flushPromises();

    expect(wrapper.find('[data-venda-aviso]').text()).toBe(
      'Não deu para começar. Tente de novo.'
    );
    expect(wrapper.find('[data-venda-cancelar]').exists()).toBe(false);
    expect(wrapper.find('[data-venda-texto]').element.value).toBe(TEXTO);
    expect(wrapper.find('[data-venda-comecar]').text()).toBe('Tentar de novo');
  });

  it('quem volta vê que está começando, e "Cancelar" guarda o que ela escreveu para a outra visita', async () => {
    const guardado = painelDoCuidado({
      sale: venda({
        last_text: 'Outra coisa',
        request: { status: 'later', sells_text: TEXTO },
      }),
    });
    const wrapper = await montar(
      painelDoCuidado({
        sale: venda({ request: { status: 'trying', sells_text: TEXTO } }),
      })
    );
    expect(wrapper.find('[data-venda-aviso]').text()).toBe(
      'Estamos começando. Pode fechar esta tela.'
    );
    expect(wrapper.find('[data-venda-texto]').element.value).toBe(TEXTO);

    ComentariosIaAPI.pararDeVender.mockResolvedValue({ data: guardado });
    await tocar(wrapper, '[data-venda-cancelar]');
    expect(ComentariosIaAPI.pararDeVender).toHaveBeenCalledTimes(1);
    expect(recado(wrapper).text()).toBe(
      'Tudo bem, cancelamos. O que você escreveu está guardado.'
    );
    expect(wrapper.find('[data-venda-texto]').element.value).toBe(TEXTO);

    const depois = await montar(guardado);
    expect(depois.find('[data-venda-aviso]').exists()).toBe(false);
    expect(depois.find('[data-venda-texto]').element.value).toBe(TEXTO);
    expect(depois.find('[data-venda-comecar]').text()).toBe('Começar a vender');
    ComentariosIaAPI.vender.mockResolvedValue({ data: ligado(vendendo()) });
    await tocar(depois, '[data-venda-comecar]');
    expect(ComentariosIaAPI.vender.mock.lastCall[1].texto).toBe(TEXTO);
  });

  it('mudando o texto de quem já vende: guarda sozinho, e não há "Cancelar", que pararia a venda', async () => {
    rota.query = { venda: '1' };
    const wrapper = await montar(
      ligado(
        vendendo({ request: { status: 'trying', sells_text: 'Curso novo' } })
      )
    );
    expect(wrapper.find('[data-venda-aviso]').text()).toBe(
      'Estamos guardando a mudança. Pode fechar esta tela.'
    );
    expect(wrapper.find('[data-venda-cancelar]').exists()).toBe(false);
    expect(wrapper.find('[data-venda-parar]').exists()).toBe(true);
  });

  it.each([
    ['care_changed', 'alguém mexeu aqui enquanto tentávamos'],
    ['agent_not_allowed', 'Não deu para começar. Tente de novo.'],
    ['invalid_sells_text', 'Não deu para começar. Tente de novo.'],
  ])('não deu por %s: diz o motivo', async (error, frase) => {
    const wrapper = await montar(
      painelDoCuidado({
        sale: venda({
          request: { status: 'failed', error, sells_text: TEXTO },
        }),
      })
    );
    expect(wrapper.find('[data-venda-aviso]').text()).toContain(frase);
    // Ela leu o motivo: Seus posts não repete.
    expect(VendasNoDirectAPI.marcarVisto).toHaveBeenCalledTimes(1);
    expect(VendasNoDirectAPI.marcarVisto).toHaveBeenCalledWith(target);
  });

  it('com a aba escondida, o motivo só conta como lido quando ela volta', async () => {
    const aba = vi
      .spyOn(document, 'visibilityState', 'get')
      .mockReturnValue('hidden');
    await montar(
      painelDoCuidado({
        sale: venda({
          request: { status: 'failed', error: 'try_again', sells_text: TEXTO },
        }),
      })
    );
    expect(VendasNoDirectAPI.marcarVisto).not.toHaveBeenCalled();

    aba.mockReturnValue('visible');
    document.dispatchEvent(new Event('visibilitychange'));
    await flushPromises();
    expect(VendasNoDirectAPI.marcarVisto).toHaveBeenCalledTimes(1);
    aba.mockRestore();
  });

  it('um texto longo empurra o motivo para baixo da dobra: só conta como lido quando ela desce', async () => {
    dobra.aVista = false;
    await montar(
      painelDoCuidado({
        sale: venda({
          request: { status: 'failed', error: 'try_again', sells_text: TEXTO },
        }),
      })
    );
    expect(VendasNoDirectAPI.marcarVisto).not.toHaveBeenCalled();

    dobra.aVista = true;
    dobra.observadores.forEach(um => um.avisar());
    await flushPromises();
    expect(VendasNoDirectAPI.marcarVisto).toHaveBeenCalledTimes(1);
  });

  it('a mudança de quem já vende não valeu: diz que continua o texto de antes', async () => {
    rota.query = { venda: '1' };
    const wrapper = await montar(
      ligado(
        vendendo({
          request: {
            status: 'failed',
            error: 'try_again',
            sells_text: 'Curso novo',
          },
        })
      )
    );
    expect(wrapper.find('[data-venda-aviso]').text()).toBe(
      'A mudança não foi guardada. Ana continua com o texto de antes.'
    );
    expect(wrapper.find('[data-venda-texto]').element.value).toBe('Curso novo');
    expect(wrapper.find('[data-venda-mudar-primeira]').exists()).toBe(false);
  });

  it('"Continuar" abre o campo só na chegada: voltar a cuidar não abre de novo', async () => {
    rota.query = { venda: '1' };
    const wrapper = await montar(ligado(vendendo(), { care: 'paused' }));
    expect(wrapper.find('[data-venda-texto]').exists()).toBe(true);
    await tocar(wrapper, '[data-ia-back]');

    ComentariosIaAPI.saveCuidado.mockResolvedValue({
      data: ligado(vendendo()),
    });
    const voltar = wrapper
      .findAll('[data-heroi] button')
      .find(um => um.text() === 'Voltar a cuidar');
    await voltar.trigger('click');
    await flushPromises();
    expect(ComentariosIaAPI.saveCuidado).toHaveBeenCalledTimes(1);
    expect(wrapper.find('[data-venda-texto]').exists()).toBe(false);
  });

  it('"Continuar" num post desligado: quando o servidor começa, a tela conta, e não reabre o campo', async () => {
    vi.useFakeTimers();
    rota.query = { venda: '1' };
    const wrapper = await montar(
      painelDoCuidado({
        sale: venda({ request: { status: 'trying', sells_text: TEXTO } }),
      })
    );
    ComentariosIaAPI.getCuidado.mockResolvedValue({ data: ligado(vendendo()) });
    await vi.advanceTimersByTimeAsync(16000);
    await flushPromises();
    expect(wrapper.find('[data-venda-texto]').exists()).toBe(false);
    expect(recado(wrapper).text()).toContain('já está vendendo');
  });

  it('"Cancelar" só aparece depois: o segundo toque no botão não desfaz o primeiro', async () => {
    vi.useFakeTimers();
    const wrapper = await montar(
      painelDoCuidado({ sale: venda({ last_text: TEXTO }) })
    );
    ComentariosIaAPI.vender
      .mockRejectedValueOnce(falhou(503))
      .mockResolvedValueOnce({ data: { trying: true } });
    await tocar(wrapper, '[data-venda-comecar]');
    const cancelar = () => wrapper.find('[data-venda-cancelar]').classes();
    expect(cancelar()).toContain('invisible');
    expect(wrapper.find('[data-venda-texto]').element.readOnly).toBe(true);

    await vi.advanceTimersByTimeAsync(2100);
    expect(cancelar()).not.toContain('invisible');
  });

  it('a tela tentou de novo e o servidor recusou: ela fica sabendo', async () => {
    vi.useFakeTimers();
    const wrapper = await montar(
      painelDoCuidado({ sale: venda({ last_text: TEXTO }) })
    );
    ComentariosIaAPI.vender.mockRejectedValue(falhou(503));
    await tocar(wrapper, '[data-venda-comecar]');
    ComentariosIaAPI.vender.mockRejectedValue(falhou(403));
    await vi.advanceTimersByTimeAsync(16000);
    await flushPromises();
    expect(wrapper.find('[data-venda-aviso]').exists()).toBe(false);
    expect(useAlert).toHaveBeenCalledTimes(1);
  });

  it('"Desfazer" que não valeu: continua à mão, e o que segue tentando abre no campo', async () => {
    const wrapper = await montar(ligado(vendendo()));
    await tocar(wrapper, '[data-ia-ajustes]');
    await tocar(wrapper, '[data-ia-ajuste="vende"]');
    const parou = ligado(
      venda({ attendant: { id: 3, name: 'Ana', only_welcomes: false } })
    );
    ComentariosIaAPI.pararDeVender.mockResolvedValue({ data: parou });
    ComentariosIaAPI.getCuidado.mockResolvedValue({ data: parou });
    await tocar(wrapper, '[data-venda-parar]');

    ComentariosIaAPI.vender.mockRejectedValueOnce(falhou(403));
    await tocar(wrapper, '[data-venda-recado-acao]');
    expect(wrapper.find('[data-venda-recado-acao]').text()).toBe('Desfazer');

    ComentariosIaAPI.vender
      .mockRejectedValueOnce(falhou(503))
      .mockResolvedValueOnce({ data: { trying: true } });
    await tocar(wrapper, '[data-venda-recado-acao]');
    expect(wrapper.find('[data-venda-texto]').element.value).toBe(TEXTO);
    expect(wrapper.find('[data-venda-aviso]').text()).toContain(
      'Estamos começando'
    );
  });

  it('sair para criar um agente no meio não perde o que ela vende', async () => {
    const semNinguem = painelDoCuidado({
      responders: [
        {
          network: 'instagram',
          agente: null,
          direct: null,
          motivo: 'sem_porta',
        },
      ],
      agents: [],
      sale: venda(),
    });
    ComentariosIaAPI.promessa.mockResolvedValue({ data: { promises: true } });
    ComentariosIaAPI.previa.mockResolvedValue({
      data: { recebe: { sample: true }, nao: null },
    });
    ComentariosIaAPI.rascunho.mockResolvedValue({
      data: { status: 'ready', message: 'Oi! Aqui está o e-book.' },
    });
    const wrapper = await montar(semNinguem);
    await escrever(wrapper, TEXTO);
    await tocar(wrapper, '[data-venda-comecar]');
    await tocar(wrapper, '[data-ia-dono-previous]');
    await tocar(wrapper, '[data-acao="criar"]');
    wrapper.unmount();
    montadas.pop();

    rota.query = { agente: '7', novo: '1', modos: 'comment,private' };
    const depois = await montar(painelDoCuidado({ sale: venda() }));
    await depois.find('[data-ia-dono-message]').setValue(PRONTA);
    await tocar(depois, '[data-ia-dono-next]');
    ComentariosIaAPI.vender.mockResolvedValue({ data: ligado(vendendo()) });
    await tocar(depois, '[data-ia-dono-start]');
    expect(ComentariosIaAPI.vender.mock.lastCall[1]).toMatchObject({
      texto: TEXTO,
      cuidado: { message: PRONTA, quem: { agent_id: 7 } },
    });
  });

  it('saiu para criar um agente e desistiu: volta aonde estava, com a mensagem que escreveu', async () => {
    const semNinguem = painelDoCuidado({
      responders: [
        {
          network: 'instagram',
          agente: null,
          direct: null,
          motivo: 'sem_porta',
        },
      ],
      agents: [],
      sale: venda(),
    });
    const wrapper = await montar(semNinguem);
    await escrever(wrapper, TEXTO);
    await tocar(wrapper, '[data-venda-mudar-primeira]');
    await wrapper.find('[data-ia-dono-message]').setValue('Outra mensagem');
    await tocar(wrapper, '[data-ia-dono-previous]');
    await tocar(wrapper, '[data-acao="criar"]');
    wrapper.unmount();
    montadas.pop();

    const depois = await montar(painelDoCuidado({ sale: venda() }));
    await tocar(depois, '[data-ia-dono-next]');
    expect(depois.find('[data-ia-dono-message]').element.value).toBe(
      'Outra mensagem'
    );
  });

  it('o rascunho que não responde não segura o começo para sempre', async () => {
    vi.useFakeTimers();
    ComentariosIaAPI.rascunho.mockReturnValue(new Promise(() => {}));
    const wrapper = await montar(
      painelDoCuidado({ sale: venda({ last_text: TEXTO }) })
    );
    await tocar(wrapper, '[data-venda-comecar]');
    expect(wrapper.find('[data-ia-dono]').exists()).toBe(false);

    await vi.advanceTimersByTimeAsync(PRAZO_DA_CHAMADA_MS);
    await flushPromises();
    expect(wrapper.find('[data-ia-dono-message]').exists()).toBe(true);
  });

  it('quem já foi chamada e escreveu de novo volta a esperar', async () => {
    vi.spyOn(window, 'open').mockReturnValue(null);
    const wrapper = await montar(ligado(vendendo({ waiting: [MARI] })));
    await tocar(wrapper, '[data-ia-primeira] [data-ia-botao]');
    expect(topo(wrapper)).not.toContain('Mari quer comprar');

    const deNovo = { ...MARI, at: new Date().toISOString() };
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: ligado(vendendo({ waiting: [deNovo] })),
    });
    await wrapper.setProps({ target: { ...target } });
    await flushPromises();
    expect(topo(wrapper)).toContain('Mari quer comprar');
  });

  it.each([
    ['com o número já dado, ele fica', '+5511987654321', 0],
    ['sem número, não pergunta de novo', null, 1],
  ])('o navegador recusou o aviso: %s', async (_caso, phone, vezes) => {
    const guardar = vi.fn().mockResolvedValue(null);
    const pedido = mount(PedidoDeAviso, {
      props: {
        nome: 'Ana',
        avisos: {
          avisos: avisos({ phone, whatsapp: false }),
          guardar,
          noAparelho: vi.fn().mockResolvedValue(false),
          guardando: false,
          celular: false,
          podeNoAparelho: true,
        },
      },
      global: {
        plugins: [
          createI18n({
            legacy: false,
            locale: 'pt_BR',
            messages: { pt_BR: ptBR },
          }),
        ],
      },
    });
    montadas.push(pedido);
    await pedido.find('[data-heroi] button').trigger('click');
    await flushPromises();
    expect(guardar).toHaveBeenCalledTimes(vezes);
    expect(pedido.emitted('pronto')).toEqual([['SEM_OUTRO']]);
  });

  it('de outra visita, "Tentar de novo" manda o texto guardado e liga o cuidado', async () => {
    const wrapper = await montar(
      painelDoCuidado({
        sale: venda({
          request: { status: 'failed', error: 'try_again', sells_text: TEXTO },
        }),
      })
    );
    ComentariosIaAPI.vender.mockResolvedValue({ data: ligado(vendendo()) });
    await tocar(wrapper, '[data-venda-comecar]');

    expect(ComentariosIaAPI.vender.mock.lastCall[1]).toMatchObject({
      texto: TEXTO,
      cuidado: { message: PRONTA },
    });
    expect(recado(wrapper).text()).toContain('já está vendendo');
  });

  it('"Continuar", em Seus posts, abre no campo do post que já responde', async () => {
    rota.query = { venda: '1' };
    const wrapper = await montar(
      ligado(
        venda({
          request: { status: 'failed', error: 'try_again', sells_text: TEXTO },
        })
      )
    );
    expect(wrapper.find('[data-venda-texto]').element.value).toBe(TEXTO);
    expect(wrapper.find('[data-venda-aviso]').attributes()).toMatchObject({
      'data-venda-aviso': 'nao_deu',
    });

    ComentariosIaAPI.vender.mockResolvedValue({ data: ligado(vendendo()) });
    await tocar(wrapper, '[data-venda-comecar]');
    expect(wrapper.find('[data-venda-vender]').exists()).toBe(false);
    expect(recado(wrapper).text()).toContain('já está vendendo');
  });

  it('nem o servidor soube: a tela não culpa a internet e continua tentando sozinha', async () => {
    vi.useFakeTimers();
    const wrapper = await montar(
      painelDoCuidado({ sale: venda({ last_text: TEXTO }) })
    );
    ComentariosIaAPI.vender.mockRejectedValue(falhou(503));
    await tocar(wrapper, '[data-venda-comecar]');
    expect(wrapper.find('[data-venda-aviso]').text()).toBe(
      'Não deu agora. Deixe esta tela aberta: tentamos de novo sozinhos.'
    );

    ComentariosIaAPI.vender.mockResolvedValue({ data: ligado(vendendo()) });
    await vi.advanceTimersByTimeAsync(16000);
    await flushPromises();
    expect(recado(wrapper).text()).toContain('já está vendendo');
  });

  it('a venda valeu, e só a resposta se perdeu: repetir o pedido ainda conta como começo', async () => {
    vi.useFakeTimers();
    rota.query = { venda: '1' };
    const wrapper = await montar(
      ligado(venda({ last_text: TEXTO }), { queue: { waiting: 1 } })
    );
    ComentariosIaAPI.vender.mockRejectedValue(falhou(503));
    await tocar(wrapper, '[data-venda-comecar]');

    // A tela relê sozinha e já vê a venda ligada, antes de o pedido repetido passar.
    const valendo = ligado(vendendo(), { queue: { waiting: 1 } });
    ComentariosIaAPI.getCuidado.mockResolvedValue({ data: valendo });
    await vi.advanceTimersByTimeAsync(65000);
    expect(wrapper.find('[data-venda-parar]').exists()).toBe(true);
    ComentariosIaAPI.vender.mockResolvedValue({ data: valendo });
    await vi.advanceTimersByTimeAsync(16000);
    await flushPromises();

    expect(recado(wrapper).text()).toBe(
      'Pronto. Ana já está vendendo por aqui.'
    );
  });

  it('mudou o texto depois da falha: o botão manda o texto novo', async () => {
    const wrapper = await montar(
      painelDoCuidado({ sale: venda({ last_text: TEXTO }) })
    );
    ComentariosIaAPI.vender.mockRejectedValue(falhou(503));
    await tocar(wrapper, '[data-venda-comecar]');
    await escrever(wrapper, 'Mentoria, R$ 397');
    expect(wrapper.find('[data-venda-aviso]').exists()).toBe(false);
    expect(wrapper.find('[data-venda-comecar]').text()).toBe(
      'Começar a vender'
    );

    ComentariosIaAPI.vender.mockResolvedValue({ data: ligado(vendendo()) });
    await tocar(wrapper, '[data-venda-comecar]');
    expect(ComentariosIaAPI.vender.mock.lastCall[1].texto).toBe(
      'Mentoria, R$ 397'
    );
  });

  it('enquanto começa, o texto não muda: o que a tela mostra é o que foi mandado', async () => {
    const wrapper = await montar(
      painelDoCuidado({ sale: venda({ last_text: TEXTO }) })
    );
    let responder;
    ComentariosIaAPI.vender.mockReturnValueOnce(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    await tocar(wrapper, '[data-venda-comecar]');
    const campo = () => wrapper.find('[data-venda-texto]').element;
    expect(campo().readOnly).toBe(true);

    responder({ data: ligado(vendendo()) });
    await flushPromises();
    expect(recado(wrapper).text()).toContain('já está vendendo');
  });

  it('o exemplo largado no meio não fica escrevendo, e o mesmo texto pede outro', async () => {
    const wrapper = await montar(painelDoCuidado({ sale: venda() }));
    ComentariosIaAPI.exemploDaVenda.mockImplementationOnce(
      (_alvo, _texto, signal) =>
        new Promise((_, recusar) => {
          signal.addEventListener('abort', () => recusar(new Error('largado')));
        })
    );
    await escrever(wrapper, TEXTO);
    ComentariosIaAPI.vender.mockRejectedValue(falhou(503));
    await tocar(wrapper, '[data-venda-comecar]');
    await wrapper.find('[data-venda-texto]').setValue(`${TEXTO}!`);
    await flushPromises();
    await escrever(wrapper, TEXTO);

    expect(ComentariosIaAPI.exemploDaVenda).toHaveBeenCalledTimes(2);
    expect(wrapper.find('[data-venda-resposta]').text()).toBe(
      'R$ 497, por aqui: acme.com/m'
    );
  });

  it('ajustes: "Outros comentários" só aparece com algum, e "Pausar" diz que o post fica no ar', async () => {
    const wrapper = await montar(ligado(vendendo()));
    await tocar(wrapper, '[data-ia-ajustes]');
    expect(wrapper.find('[data-ia-ajuste="outros"]').exists()).toBe(false);
    expect(wrapper.find('[data-ia-ajuste="pausar"]').text()).toBe(
      'Pausar este postO post continua no ar.'
    );
    wrapper.unmount();
    montadas.pop();

    const comEscondido = await montar(
      ligado(vendendo(), {
        hidden: [
          { id: 'h1', network: 'instagram', text: 'spam', from: 'x', kind: '' },
        ],
      })
    );
    await tocar(comEscondido, '[data-ia-ajustes]');
    await tocar(comEscondido, '[data-ia-ajuste="outros"]');
    expect(comEscondido.find('[data-ia-outros="escondidos"]').exists()).toBe(
      true
    );
  });

  it('o Direct parou e ninguém entra com um toque: quem cuida dos agentes vai para Agentes', async () => {
    const wrapper = await montar(
      ligado(vendendo({ direct_stopped: true, entry: null, attendant: null }))
    );
    expect(topo(wrapper)).toContain('Seu Direct está sem resposta');
    expect(topo(wrapper)).not.toContain('Mande o link');
    const botao = wrapper
      .findAll('[data-heroi] button')
      .find(um => um.text() === 'Abrir Agentes');
    await botao.trigger('click');
    expect(push).toHaveBeenCalledWith(
      expect.objectContaining({ name: 'autonomia_agents_index' })
    );
  });

  it('sem internet, não promete que pode sair e tenta quando ela volta', async () => {
    const wrapper = await montar(
      painelDoCuidado({ sale: venda({ last_text: TEXTO }) })
    );
    const online = vi.spyOn(navigator, 'onLine', 'get').mockReturnValue(false);
    ComentariosIaAPI.vender.mockRejectedValueOnce(falhou());
    await tocar(wrapper, '[data-venda-comecar]');
    expect(wrapper.find('[data-venda-aviso]').text()).toContain(
      'Sua internet caiu'
    );

    online.mockRestore();
    ComentariosIaAPI.vender.mockResolvedValue({ data: ligado(vendendo()) });
    window.dispatchEvent(new Event('online'));
    await flushPromises();
    expect(recado(wrapper).text()).toContain('já está vendendo');
  });

  it('outra pessoa entrou no Direct: a frase muda, e nada foi feito', async () => {
    const wrapper = await montar(
      painelDoCuidado({ sale: venda({ last_text: TEXTO }) })
    );
    ComentariosIaAPI.vender.mockRejectedValue(falhou(422, 'attendant_changed'));
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painelDoCuidado({
        sale: venda({ entry: { action: 'poe', name: 'Bia' } }),
      }),
    });
    await tocar(wrapper, '[data-venda-comecar]');

    expect(wrapper.find('[data-venda-aviso]').text()).toContain('Mudou quem');
    expect(wrapper.find('[data-venda-no-direct]').text()).toContain('Bia');
    expect(wrapper.find('[data-venda-texto]').element.value).toBe(TEXTO);
  });

  it('quem quer comprar vai para o alto; chamar abre o WhatsApp, e dá para voltar atrás', async () => {
    const abrir = vi.spyOn(window, 'open').mockReturnValue(null);
    const wrapper = await montar(
      ligado(vendendo({ waiting: [MARI], wanted: 3 }), {
        results: { sent: 41, replied: 19, public: 0 },
      })
    );
    expect(topo(wrapper)).toContain('Mari quer comprar');
    expect(topo(wrapper)).toContain('Prefere à noite');
    expect(wrapper.find('[data-venda-telefone]').text()).toBe(
      '(11) 98888-1234'
    );

    await tocar(wrapper, '[data-ia-primeira] [data-ia-botao]');
    expect(abrir).toHaveBeenCalledWith(
      'https://wa.me/5511988881234',
      '_blank',
      'noopener'
    );
    expect(VendasNoDirectAPI.marcarChamada).toHaveBeenCalledWith(12, true);
    expect(topo(wrapper)).toContain('Ana está cuidando de tudo');
    expect(recado(wrapper).text()).toContain('Abrimos o WhatsApp de Mari.');

    await tocar(wrapper, '[data-venda-recado-acao]');
    expect(VendasNoDirectAPI.marcarChamada).toHaveBeenLastCalledWith(12, false);
    expect(topo(wrapper)).toContain('Mari quer comprar');

    await tocar(wrapper, '[data-ia-numero="QUISERAM"]');
    expect(push).toHaveBeenCalledWith({
      name: 'home',
      params: {},
      query: { quis_comprar: 55 },
    });
  });

  it('sem telefone: com o Direct aberto, a conversa; fechado, o comentário de onde veio', async () => {
    const aberta = { ...MARI, phone: null, best_time: null };
    const wrapper = await montar(ligado(vendendo({ waiting: [aberta] })));
    expect(topo(wrapper)).toContain('“quero sim!”');
    await tocar(wrapper, '[data-ia-primeira] [data-ia-botao]');
    expect(push).toHaveBeenCalledWith(MARI.conversation_path);

    const fechada = {
      ...aberta,
      direct_open: false,
      comment: { network: 'instagram', comment_id: 'c9' },
    };
    const outra = await montar(ligado(vendendo({ waiting: [fechada] })));
    await tocar(outra, '[data-ia-primeira] [data-ia-botao]');
    expect(push).toHaveBeenCalledTimes(1);
    expect(outra.text()).toContain('Mari');
    expect(outra.find('textarea').exists()).toBe(true);
  });

  it('apagar o texto para de vender, e dá para desfazer', async () => {
    const wrapper = await montar(ligado(vendendo()));
    await tocar(wrapper, '[data-ia-ajustes]');
    expect(wrapper.find('[data-ia-ajuste="vende"]').text()).toContain(TEXTO);
    expect(wrapper.find('[data-ia-ajuste="avisos"]').text()).toContain(
      '3 avisos · (11) 98765-4321'
    );
    await tocar(wrapper, '[data-ia-ajuste="vende"]');
    await escrever(wrapper, '');
    ComentariosIaAPI.pararDeVender.mockResolvedValue({
      data: ligado(
        venda({ attendant: { id: 3, name: 'Ana', only_welcomes: false } })
      ),
    });
    await tocar(wrapper, '[data-venda-comecar]');
    expect(ComentariosIaAPI.pararDeVender).toHaveBeenCalledWith(target);
    expect(recado(wrapper).text()).toContain('Ana não oferece mais');

    ComentariosIaAPI.vender.mockResolvedValue({ data: ligado(vendendo()) });
    await tocar(wrapper, '[data-venda-recado-acao]');
    expect(ComentariosIaAPI.vender.mock.lastCall[1].texto).toBe(TEXTO);
    expect(recado(wrapper).text()).toBe('Pronto. Ana voltou a vender aqui.');
  });

  it('mudar o texto guarda e volta para o post', async () => {
    const wrapper = await montar(ligado(vendendo()));
    await tocar(wrapper, '[data-ia-ajustes]');
    await tocar(wrapper, '[data-ia-ajuste="vende"]');
    await escrever(wrapper, 'Mentoria, R$ 397');
    ComentariosIaAPI.vender.mockResolvedValue({ data: ligado(vendendo()) });
    await tocar(wrapper, '[data-venda-comecar]');

    expect(ComentariosIaAPI.vender.mock.lastCall[1]).toMatchObject({
      texto: 'Mentoria, R$ 397',
      cuidado: undefined,
    });
    expect(recado(wrapper).text()).toBe(
      'Guardado. Já vale na próxima conversa.'
    );
  });

  it('o post que já respondia começa a vender pelo convite: é começo, e não mudança guardada', async () => {
    const wrapper = await montar(ligado(venda({ last_text: TEXTO })));
    await tocar(wrapper, '[data-venda-convite] button');
    ComentariosIaAPI.vender.mockResolvedValue({ data: ligado(vendendo()) });
    await tocar(wrapper, '[data-venda-comecar]');

    expect(recado(wrapper).text()).toBe(
      'Pronto. Ana já está vendendo por aqui.'
    );
  });

  it('quem já vende e chega direto no campo também lê que a mudança foi guardada', async () => {
    rota.query = { venda: '1' };
    const wrapper = await montar(ligado(vendendo()));
    await escrever(wrapper, 'Mentoria, R$ 397');
    ComentariosIaAPI.vender.mockResolvedValue({ data: ligado(vendendo()) });
    await tocar(wrapper, '[data-venda-comecar]');

    expect(recado(wrapper).text()).toBe(
      'Guardado. Já vale na próxima conversa.'
    );
  });

  it('pausado: diz que ela continua no Direct, e dá para tirar e desfazer', async () => {
    const wrapper = await montar(ligado(vendendo(), { care: 'paused' }));
    expect(topo(wrapper)).toContain('Você pausou este post');
    expect(topo(wrapper)).toContain('No Direct, Ana continua.');

    VendasNoDirectAPI.tirarDoDirect.mockResolvedValue({});
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: ligado(
        vendendo({
          attendant: null,
          direct_stopped: true,
          entry: { action: 'poe', name: 'Ana' },
        }),
        { care: 'paused' }
      ),
    });
    await tocar(wrapper, '[data-venda-tirar]');
    expect(VendasNoDirectAPI.tirarDoDirect).toHaveBeenCalledWith(3, 8);
    expect(topo(wrapper)).toContain('Um toque, e Ana volta aos dois.');
    expect(recado(wrapper).text()).toContain('Ana saiu do Direct.');

    VendasNoDirectAPI.porDeVolta.mockResolvedValue({});
    await tocar(wrapper, '[data-venda-recado-acao]');
    expect(VendasNoDirectAPI.porDeVolta).toHaveBeenCalledWith(8, {
      action: 'poe',
      name: 'Ana',
    });
  });

  it('o Direct sem ninguém: um toque a coloca de volta', async () => {
    const wrapper = await montar(
      ligado(
        vendendo({
          attendant: null,
          direct_stopped: true,
          entry: { action: 'poe', name: 'Ana' },
          waiting: [MARI],
        })
      )
    );
    expect(topo(wrapper)).toContain('Seu Direct está sem resposta');
    expect(wrapper.findAll('[data-ia-linha]')).toHaveLength(1);

    VendasNoDirectAPI.porDeVolta.mockResolvedValue({});
    ComentariosIaAPI.getCuidado.mockResolvedValue({ data: ligado(vendendo()) });
    await tocar(wrapper, '[data-ia-botao]');
    expect(recado(wrapper).text()).toBe(
      'Pronto. Ana já está respondendo no seu Direct.'
    );
  });

  it('"Me avisar": o número da empresa é recusado, e o outro vale', async () => {
    const wrapper = await montar(ligado(vendendo()), { lidos: avisos() });
    await tocar(wrapper, '[data-venda-convite] button');
    expect(topo(wrapper)).toContain('Falta só dizer onde Ana te avisa');

    const campo = () => wrapper.find('input[type="tel"]');
    await campo().setValue('11987654321');
    VendasNoDirectAPI.saveAvisos.mockRejectedValueOnce(
      falhou(422, 'company_number')
    );
    await wrapper.find('form').trigger('submit');
    await flushPromises();
    expect(wrapper.find('[data-venda-aviso-erro]').text()).toContain(
      'Esse número é o da empresa'
    );
    expect(campo().element.value).toBe('');
    expect(wrapper.find('[data-venda-sem-outro]').exists()).toBe(true);

    await campo().setValue('11977776666');
    VendasNoDirectAPI.saveAvisos.mockResolvedValue({
      data: avisos({ phone: '+5511977776666' }),
    });
    await wrapper.find('form').trigger('submit');
    await flushPromises();
    expect(VendasNoDirectAPI.saveAvisos).toHaveBeenLastCalledWith({
      phone: '+5511977776666',
    });
    expect(recado(wrapper).text()).toBe(
      'Pronto. Ana te avisa no seu WhatsApp.'
    );
    expect(topo(wrapper)).toContain('Tudo pronto');
  });

  it('"Quando Ana te avisa": cada toque já vale, e "Voltar" refaz o caminho', async () => {
    const wrapper = await montar(ligado(vendendo()));
    await tocar(wrapper, '[data-ia-ajustes]');
    await tocar(wrapper, '[data-ia-ajuste="avisos"]');
    VendasNoDirectAPI.saveAvisos.mockResolvedValue({
      data: { ...AVISADA, price: false },
    });
    await tocar(wrapper, '[data-venda-aviso-chave="price"]');
    expect(VendasNoDirectAPI.saveAvisos).toHaveBeenCalledWith({ price: false });
    expect(wrapper.text()).toContain('Sem o aviso, você vê em Seus posts');

    await tocar(wrapper, '[data-ia-back]');
    expect(wrapper.find('[data-ia-ajuste="avisos"]').text()).toContain(
      '2 de 3 avisos'
    );
    await tocar(wrapper, '[data-ia-back]');
    expect(wrapper.find('[data-ia-ajustes]').exists()).toBe(true);
    expect(wrapper.emitted('back')).toBeUndefined();
  });

  it('"Alterar", na página do agente, abre no campo e volta para lá', async () => {
    rota.query = { vende: '3' };
    const wrapper = await montar(ligado(vendendo()));
    expect(wrapper.find('[data-venda-texto]').element.value).toBe(TEXTO);
    ComentariosIaAPI.vender.mockResolvedValue({ data: ligado(vendendo()) });
    await escrever(wrapper, 'Outra');
    await tocar(wrapper, '[data-venda-comecar]');
    expect(wrapper.emitted('back')).toHaveLength(1);
  });

  it('o link que não abre vira uma linha embaixo do campo, sem travar', async () => {
    ComentariosIaAPI.exemploDaVenda.mockResolvedValue({
      data: { status: 'ready', person: 'a', reply: 'b', broken_link: true },
    });
    const wrapper = await montar(painelDoCuidado({ sale: venda() }));
    await escrever(wrapper, TEXTO);
    expect(wrapper.find('[data-venda-link-ruim]').text()).toContain(
      'Este link não abre.'
    );
    expect(wrapper.find('[data-venda-comecar]').text()).toBe(
      'Começar a vender'
    );
  });
});
