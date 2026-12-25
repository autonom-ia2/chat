import { computed, nextTick, ref } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import InboxMembersAPI from 'dashboard/api/inboxMembers';
import PrimeirosPassosAPI from 'dashboard/api/primeirosPassos';
import WahaInboxAPI from 'dashboard/api/wahaInbox';
import onboarding from 'dashboard/i18n/locale/pt_BR/onboardingTrail.json';
import { useConectarPeloFacebook } from 'dashboard/routes/dashboard/settings/inbox/canais/conectar/useConectarPeloFacebook';
import {
  guardarVolta,
  lerVolta,
} from 'dashboard/routes/dashboard/autonomia/agentes/utils/voltaAoAgente';
import {
  esquecerVoltaAoGuia,
  veioDoGuia,
} from 'dashboard/routes/dashboard/settings/inbox/canais/conectar/fimDaJornada';
import { useConexaoPorQr } from 'dashboard/routes/dashboard/settings/inbox/settingsPage/useConexaoPorQr';
import { abrirWhatsapp } from '../abrirWhatsapp';
import ConectarWhatsapp from '../ConectarWhatsapp.vue';

const empurrar = vi.fn();
const celular = ref(false);
const temFacebook = ref(true);
const traduzir = (chave, valores = {}) => {
  const achado = chave
    .split('.')
    .reduce((no, parte) => no?.[parte], onboarding);
  if (typeof achado !== 'string') return chave;
  return Object.entries(valores).reduce(
    (texto, [nome, valor]) => texto.split(`{${nome}}`).join(valor),
    achado
  );
};

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: traduzir, locale: { value: 'pt_BR' } }),
  I18nT: {
    props: ['keypath', 'tag', 'scope'],
    template:
      '<span>{{ keypath }}<slot name="onde" /><slot name="depois" /><slot name="fim" /></span>',
  },
}));
vi.mock('vue-router', () => ({
  useRouter: () => ({ push: empurrar }),
  useRoute: () => ({ params: { accountId: '7' }, query: {} }),
}));
vi.mock('@vueuse/core', async original => ({
  ...(await original()),
  useMediaQuery: () => celular,
}));
vi.mock('shared/helpers/clipboard', () => ({
  copyTextToClipboard: vi.fn().mockResolvedValue(),
}));
vi.mock('dashboard/api/inboxMembers', () => ({
  default: { show: vi.fn(), create: vi.fn() },
}));
vi.mock('dashboard/api/primeirosPassos', () => ({
  // A cena da primeira resposta tem o próprio spec: aqui ela fica sem rede.
  default: { pedir: vi.fn(), teste: async () => null },
}));
vi.mock('dashboard/api/wahaInbox', () => ({ default: { create: vi.fn() } }));
vi.mock('../abrirWhatsapp', () => ({ abrirWhatsapp: vi.fn() }));
vi.mock(
  'dashboard/routes/dashboard/settings/inbox/canais/conectar/useFacebookDisponivel',
  () => ({
    useFacebookDisponivel: () => ({ temFacebook, foraDoAr: ref(false) }),
  })
);
vi.mock(
  'dashboard/routes/dashboard/settings/inbox/canais/conectar/useConectarPeloFacebook',
  () => ({ useConectarPeloFacebook: vi.fn() })
);
vi.mock(
  'dashboard/routes/dashboard/settings/inbox/settingsPage/useConexaoPorQr',
  () => ({ useConexaoPorQr: vi.fn() })
);

const NUMERO = '+5541999880142';
const CANAL = {
  id: 42,
  // Como o servidor manda: o nome sem o "+".
  name: NUMERO.slice(1),
  channel_type: 'Channel::Api',
  waha_provider: true,
  waha_nunca_conectada: true,
  waha_sem_conversas: true,
  waha_phone_number: NUMERO,
};
const OFICIAL = {
  id: 50,
  name: 'Pneus Sul',
  channel_type: 'Channel::Whatsapp',
  phone_number: NUMERO,
};

describe('ConectarWhatsapp', () => {
  let canais;
  let semLista;
  let esperaDaLista;
  let conexao;
  let facebook;
  let conectarPeloFacebook;
  let apagar;
  let wrapper;

  const abrir = async (props = {}) => {
    const store = createStore({
      state: { lista: canais },
      mutations: {
        lista: (state, nova) => {
          state.lista = nova;
        },
      },
      getters: {
        'inboxes/getInboxes': state => state.lista,
        getCurrentUser: () => ({ id: 1, name: 'Carla' }),
        'accounts/getAccount': () => () => ({ id: 7 }),
        'accounts/isFeatureEnabledonAccount': () => () => true,
        'globalConfig/get': () => ({}),
        'globalConfig/isOnChatwootCloud': () => false,
        'globalConfig/isMetaInboxCreationDisabled': () => false,
        'globalConfig/isMetaMessageSendingDisabled': () => false,
      },
      actions: {
        'inboxes/get': async ({ commit }) => {
          await esperaDaLista;
          if (semLista) return false;
          commit('lista', [...canais]);
          return true;
        },
        'inboxes/delete': (_, id) => apagar(id),
      },
    });
    wrapper = mount(ConectarWhatsapp, {
      props: { nome: 'Carla', empresa: 'Pneus Sul', ...props },
      global: {
        plugins: [store],
        mocks: { $t: traduzir, $te: chave => traduzir(chave) !== chave },
        stubs: {
          PedirAoSuporte: {
            props: ['rotulo', 'motivo'],
            template: '<i data-suporte :data-motivo="motivo">{{ rotulo }}</i>',
          },
          CampoDeTelefone: {
            props: ['modelValue', 'erro'],
            emits: ['update:modelValue'],
            template:
              '<div><input :value="modelValue" @input="$emit(\'update:modelValue\', $event.target.value)" /><em>{{ erro }}</em></div>',
          },
        },
      },
    });
    await flushPromises();
  };
  const fala = () => wrapper.emitted('fala').at(-1)[0];
  const tocar = async rotulo => {
    const botao = wrapper
      .findAll('button')
      .find(cada => cada.text().includes(rotulo));
    await botao.trigger('click');
    await flushPromises();
  };
  const digitarOutroNumero = async numero => {
    await wrapper.find('input').setValue(numero);
    await tocar('Preparar o código');
  };

  beforeEach(() => {
    vi.clearAllMocks();
    canais = [];
    semLista = false;
    esperaDaLista = null;
    celular.value = false;
    temFacebook.value = true;
    esquecerVoltaAoGuia();
    apagar = vi.fn().mockResolvedValue();
    const status = ref('awaiting_scan');
    conexao = {
      status,
      connected: computed(() => status.value === 'connected'),
      lostAccess: ref(false),
      wrongPhone: ref(false),
      ban: ref(null),
      otherPerson: ref(null),
      problem: ref(''),
      isExpired: computed(() => status.value === 'failed'),
      isStopped: ref(false),
      isBlocked: ref(false),
      noAnswer: ref(false),
      isShowingCode: ref(false),
      isQrLate: ref(false),
      canUseCode: ref(true),
      stuckAlone: ref(false),
      stalled: ref(false),
      qrDataUrl: ref('data:image/png;base64,qr'),
      isFinishing: ref(false),
      pairingCode: ref(''),
      askingCode: ref(false),
      isReconnecting: ref(false),
      blockReason: ref(''),
      tapReconnect: vi.fn(),
      requestCode: vi.fn(async () => {
        conexao.pairingCode.value = 'K7QM-2XTR';
      }),
    };
    useConexaoPorQr.mockReturnValue(conexao);
    facebook = {
      estado: ref('inicio'),
      numeroRepetido: ref(''),
      canalDoNumero: ref(null),
      naoVeAJanela: ref(false),
      conectar: vi.fn(),
      recomecar: vi.fn(),
      abrirAJanelaDeNovo: vi.fn(),
    };
    useConectarPeloFacebook.mockImplementation(({ aoConectar }) => {
      conectarPeloFacebook = aoConectar;
      return facebook;
    });
    InboxMembersAPI.show.mockResolvedValue({ data: { payload: [] } });
    InboxMembersAPI.create.mockResolvedValue({});
    PrimeirosPassosAPI.pedir.mockResolvedValue({});
    WahaInboxAPI.create.mockImplementation(async () => {
      canais = [...canais, CANAL];
      return { data: { id: 42, name: NUMERO, existing: false } };
    });
  });
  afterEach(() => wrapper.unmount());

  it('diz o número, lê o QR Code e a tela segue sozinha', async () => {
    await abrir();
    expect(wrapper.text()).toContain('Qual é o WhatsApp da empresa?');

    await digitarOutroNumero(NUMERO);
    expect(WahaInboxAPI.create).toHaveBeenCalledWith({
      phone: NUMERO,
      name: NUMERO,
      aiAgent: true,
    });
    expect(wrapper.find('[data-qr] img').exists()).toBe(true);
    ['três pontinhos ⋮', 'Configurações', 'Aparelhos conectados'].forEach(
      onde => expect(wrapper.find('ol').text()).toContain(onde)
    );
    expect(fala()).toContain('Agora é com você');

    conexao.status.value = 'connected';
    await flushPromises();
    expect(wrapper.text()).toContain('WhatsApp conectado');
    expect(wrapper.emitted('conectou')).toHaveLength(1);
    expect(InboxMembersAPI.create).toHaveBeenCalledWith({
      inbox_id: 42,
      user_ids: [1],
    });
    expect(PrimeirosPassosAPI.pedir.mock.calls).toEqual([
      ['conectou', { caixa: 42 }],
    ]);
    expect(apagar).not.toHaveBeenCalled();
  });

  it('voltou com o WhatsApp já conectado: o horário da empresa vale nele', async () => {
    canais = [{ ...CANAL, waha_nunca_conectada: false }];
    await abrir();
    expect(wrapper.text()).toContain('WhatsApp conectado');
    expect(PrimeirosPassosAPI.pedir.mock.calls).toEqual([
      ['conectou', { caixa: 42 }],
    ]);
  });

  it('quem já escolheu a equipe do canal não perde a escolha', async () => {
    canais = [CANAL];
    InboxMembersAPI.show.mockResolvedValue({ data: { payload: [{ id: 9 }] } });
    await abrir();
    conexao.status.value = 'connected';
    await flushPromises();
    expect(InboxMembersAPI.create).not.toHaveBeenCalled();
  });

  it('voltou outro dia: cai direto no código, com a fala de volta', async () => {
    canais = [CANAL];
    await abrir({ voltou: true });
    expect(wrapper.find('[data-qr]').exists()).toBe(true);
    expect(fala()).toContain('Que bom te ver de novo, Carla!');
  });

  it('no celular, pede o código sozinho, copia e abre o WhatsApp', async () => {
    celular.value = true;
    canais = [CANAL];
    await abrir();
    expect(conexao.requestCode).toHaveBeenCalledTimes(1);
    expect(wrapper.find('[data-codigo]').text()).toBe('K7QM-2XTR');

    await tocar('Copiar e abrir o WhatsApp');
    expect(abrirWhatsapp).toHaveBeenCalled();
    expect(wrapper.text()).not.toContain('Não chegou o aviso?');

    document.dispatchEvent(new Event('visibilitychange'));
    await nextTick();
    expect(wrapper.text()).toContain('Não chegou o aviso?');
    expect(wrapper.text()).toContain('Copiar e abrir de novo');
  });

  it('o código que venceu é trocado sem a pessoa pedir', async () => {
    canais = [CANAL];
    await abrir();
    conexao.status.value = 'failed';
    await flushPromises();
    expect(conexao.tapReconnect).toHaveBeenCalledTimes(1);
    expect(fala()).toContain('já troquei por um novo');
  });

  it('número bloqueado: começa já com outro', async () => {
    canais = [CANAL];
    await abrir();
    conexao.ban.value = { until: null };
    await flushPromises();
    expect(wrapper.text()).toContain('O WhatsApp bloqueou este número');
    await tocar('Usar outro número');
    expect(wrapper.find('input').exists()).toBe(true);
  });

  it('conectou, e a lista de canais ainda não veio: segue conectando', async () => {
    canais = [CANAL];
    await abrir();
    conexao.status.value = 'connected';
    await nextTick();
    await nextTick();
    expect(wrapper.text()).toContain('Conectando o WhatsApp');
    expect(fala()).toContain('Deu certo!');
  });

  it('problema do nosso lado: diz de quem é e o que dá para fazer', async () => {
    canais = [CANAL];
    await abrir();
    conexao.status.value = 'engine_issue';
    await flushPromises();
    expect(wrapper.text()).toContain('Estamos arrumando a conexão');
    expect(wrapper.text()).not.toContain('Usar outro número');
    expect(wrapper.find('[data-suporte]').attributes('data-motivo')).toBe(
      'PROBLEMA_NOSSO'
    );
    expect(fala()).toContain('Isto é com a gente');

    conexao.status.value = 'unknown';
    conexao.problem.value = 'engine';
    await flushPromises();
    await tocar('Tentar agora');
    expect(conexao.tapReconnect).toHaveBeenCalled();
  });

  it('outro celular leu o código: começa de novo com o certo', async () => {
    canais = [CANAL];
    await abrir();
    conexao.status.value = 'connected';
    conexao.wrongPhone.value = true;
    await flushPromises();
    expect(wrapper.text()).toContain('Outro celular leu o código');
    expect(wrapper.emitted('conectou')).toBeUndefined();
    await tocar('Mostrar outro código');
    expect(conexao.tapReconnect).toHaveBeenCalled();
  });

  it('venceu várias vezes sem ninguém ler: espera um toque', async () => {
    canais = [CANAL];
    await abrir();
    for (let vez = 0; vez < 6; vez += 1) {
      conexao.status.value = 'failed';
      // eslint-disable-next-line no-await-in-loop
      await flushPromises();
      if (vez < 5) conexao.status.value = 'awaiting_scan';
      // eslint-disable-next-line no-await-in-loop
      await flushPromises();
    }
    expect(conexao.tapReconnect).toHaveBeenCalledTimes(5);
    expect(wrapper.text()).toContain('O código venceu');
    await tocar('Mostrar outro código');
    expect(conexao.tapReconnect).toHaveBeenCalledTimes(6);
  });

  it.each([
    ['other_account', 'Ele já atende em outra conta.'],
    ['outside', 'Ele está conectado em outro sistema.'],
    ['same_account', 'Ele já está conectado nesta conta.'],
  ])('número preso (%s): diz onde e oferece outro', async (razao, frase) => {
    canais = [CANAL];
    await abrir();
    conexao.blockReason.value = razao;
    conexao.isBlocked.value = true;
    await flushPromises();
    expect(wrapper.text()).toContain(frase);
    await tocar('Escolher outro número');
    expect(wrapper.find('input').exists()).toBe(true);
  });

  it('outra pessoa está conectando: diz quem é e acompanha', async () => {
    canais = [CANAL];
    await abrir();
    conexao.otherPerson.value = 'Bruno';
    await flushPromises();
    expect(wrapper.text()).toContain('Bruno está conectando este WhatsApp');
  });

  it('o canal foi apagado em outro lugar: pede o número de novo', async () => {
    canais = [CANAL];
    await abrir();
    canais = [];
    conexao.lostAccess.value = true;
    await flushPromises();
    expect(wrapper.find('input').element.value).toBe('');
    expect(wrapper.text()).not.toContain('Voltar para');
  });

  it('perdeu o acesso, e o canal continua lá: sai para o painel', async () => {
    canais = [CANAL];
    await abrir();
    conexao.lostAccess.value = true;
    await flushPromises();
    expect(empurrar).toHaveBeenCalledWith(
      expect.objectContaining({ name: 'home' })
    );
  });

  it('número em outra conta diz o que fazer', async () => {
    WahaInboxAPI.create.mockRejectedValue({
      response: { data: { error: 'phone_in_another_account' } },
    });
    await abrir();
    await digitarOutroNumero(NUMERO);
    expect(wrapper.text()).toContain('Ele já atende em outra conta.');
    expect(wrapper.find('[data-suporte]').attributes('data-motivo')).toBe(
      'OUTRA_CONTA'
    );
    await tocar('Escolher outro número');
    expect(wrapper.find('input').exists()).toBe(true);
  });

  it('o serviço que não respondeu é tentado de novo por dentro', async () => {
    WahaInboxAPI.create.mockRejectedValueOnce({
      response: { data: { error: 'engine_unavailable' } },
    });
    await abrir();
    await digitarOutroNumero(NUMERO);
    expect(WahaInboxAPI.create).toHaveBeenCalledTimes(2);
    expect(wrapper.find('[data-qr]').exists()).toBe(true);
  });

  it('tocou em Trocar sem querer: volta para o código', async () => {
    canais = [CANAL];
    await abrir();
    await tocar('Não consegui ler');
    await tocar('Trocar');
    expect(wrapper.find('input').element.value).toBe(NUMERO);
    await tocar('Voltar para o QR Code');
    expect(wrapper.find('[data-qr]').exists()).toBe(true);
    expect(WahaInboxAPI.create).not.toHaveBeenCalled();
  });

  it('o código falhou no computador e ela pede de novo: outra tentativa', async () => {
    vi.useFakeTimers();
    canais = [CANAL];
    conexao.requestCode.mockImplementation(async () => {});
    await abrir();
    await tocar('Não consegui ler');
    await vi.advanceTimersByTimeAsync(10000);
    expect(conexao.requestCode).toHaveBeenCalledTimes(3);
    expect(wrapper.vm.tela).toBe('qr');
    expect(wrapper.text()).toContain('Pedir ajuda ao suporte');

    wrapper.vm.levar({ ir: 'codigo' });
    await vi.advanceTimersByTimeAsync(10000);
    expect(conexao.requestCode).toHaveBeenCalledTimes(6);
    expect(wrapper.vm.tela).toBe('qr');
    vi.useRealTimers();
  });

  it('no celular, o código não veio nem na segunda vez: oferece o suporte', async () => {
    vi.useFakeTimers();
    celular.value = true;
    canais = [CANAL];
    conexao.requestCode.mockImplementation(async () => {});
    await abrir();
    await vi.advanceTimersByTimeAsync(10000);
    expect(wrapper.text()).toContain('Vamos pedir outro código');
    expect(wrapper.text()).not.toContain('Pedir ajuda ao suporte');
    await tocar('Pedir outro código');
    await vi.advanceTimersByTimeAsync(10000);
    expect(wrapper.text()).toContain('Pedir ajuda ao suporte');
    vi.useRealTimers();
  });

  it('o navegador não deixou copiar: fica na tela, com o código à vista', async () => {
    celular.value = true;
    canais = [CANAL];
    copyTextToClipboard.mockRejectedValueOnce(new Error('negado'));
    await abrir();
    await tocar('Copiar e abrir o WhatsApp');
    expect(abrirWhatsapp).not.toHaveBeenCalled();
    expect(fala()).toContain('Não deu para copiar');
    expect(wrapper.find('[data-codigo]').text()).toBe('K7QM-2XTR');
    await tocar('Abrir o WhatsApp');
    expect(abrirWhatsapp).toHaveBeenCalledTimes(1);
  });

  it('trocou o número: o canal vazio só sai quando o outro conecta', async () => {
    await abrir();
    await digitarOutroNumero(NUMERO);
    await tocar('Não consegui ler');
    await tocar('Trocar');
    WahaInboxAPI.create.mockImplementation(async () => {
      canais = [...canais, { ...CANAL, id: 43 }];
      return { data: { id: 43, name: 'x', existing: false } };
    });
    await digitarOutroNumero('+5541999880143');
    expect(apagar).not.toHaveBeenCalled();
    conexao.status.value = 'connected';
    await flushPromises();
    expect(apagar).toHaveBeenCalledTimes(1);
    expect(apagar).toHaveBeenCalledWith(42);
  });

  it('voltou outro dia e trocou o número: o canal de antes fica', async () => {
    canais = [CANAL];
    await abrir({ voltou: true });
    wrapper.vm.levar({ ir: 'numero', numero: '' });
    await flushPromises();
    WahaInboxAPI.create.mockImplementation(async () => {
      canais = [...canais, { ...CANAL, id: 43 }];
      return { data: { id: 43, name: 'x', existing: false } };
    });
    await digitarOutroNumero('+5541999880143');
    conexao.status.value = 'connected';
    await flushPromises();
    expect(wrapper.text()).toContain('WhatsApp conectado');
    expect(apagar).not.toHaveBeenCalled();
  });

  it('o canal que ficou pela metade outro dia não conta como novo', async () => {
    canais = [CANAL];
    await abrir({ voltou: true });
    WahaInboxAPI.create.mockResolvedValue({
      data: { id: 42, name: NUMERO, existing: false },
    });
    wrapper.vm.levar({ ir: 'numero', numero: NUMERO });
    await flushPromises();
    wrapper.vm.levar({ ir: 'numero', numero: '' });
    await flushPromises();
    WahaInboxAPI.create.mockImplementation(async () => {
      canais = [...canais, { ...CANAL, id: 43 }];
      return { data: { id: 43, name: 'x', existing: false } };
    });
    await digitarOutroNumero('+5541999880143');
    conexao.status.value = 'connected';
    await flushPromises();
    expect(wrapper.text()).toContain('WhatsApp conectado');
    expect(apagar).not.toHaveBeenCalled();
  });

  it('corrigiu o número enquanto a lista carregava: o errado não vira canal', async () => {
    await abrir();
    let chegou;
    esperaDaLista = new Promise(resolve => {
      chegou = resolve;
    });
    await digitarOutroNumero(NUMERO);
    await wrapper.find('input').setValue('+5541999880143');
    chegou();
    await flushPromises();
    expect(WahaInboxAPI.create).not.toHaveBeenCalled();
    await tocar('Preparar o código');
    expect(WahaInboxAPI.create).toHaveBeenCalledTimes(1);
    expect(WahaInboxAPI.create.mock.calls[0][0].phone).toBe('+5541999880143');
  });

  it('a lista não veio na hora de conectar: nenhum canal sai', async () => {
    await abrir();
    await digitarOutroNumero(NUMERO);
    wrapper.vm.levar({ ir: 'numero', numero: '' });
    await flushPromises();
    WahaInboxAPI.create.mockImplementation(async () => {
      canais = [...canais, { ...CANAL, id: 43 }];
      return { data: { id: 43, name: 'x', existing: false } };
    });
    await digitarOutroNumero('+5541999880143');
    semLista = true;
    conexao.status.value = 'connected';
    await flushPromises();
    expect(wrapper.text()).toContain('WhatsApp conectado');
    expect(apagar).not.toHaveBeenCalled();
  });

  it('o canal que ela renomeou em outra aba fica, mesmo vazio', async () => {
    await abrir();
    await digitarOutroNumero(NUMERO);
    canais = [{ ...CANAL, name: 'Vendas' }];
    wrapper.vm.levar({ ir: 'numero', numero: '' });
    await flushPromises();
    WahaInboxAPI.create.mockImplementation(async () => {
      canais = [...canais, { ...CANAL, id: 43 }];
      return { data: { id: 43, name: 'x', existing: false } };
    });
    await digitarOutroNumero('+5541999880143');
    conexao.status.value = 'connected';
    await flushPromises();
    expect(wrapper.text()).toContain('WhatsApp conectado');
    expect(apagar).not.toHaveBeenCalled();
  });

  it('pediu o código antes de dizer o número: recebe o código', async () => {
    await abrir();
    wrapper.vm.levar({ ir: 'codigo', numero: '' });
    await flushPromises();
    await digitarOutroNumero(NUMERO);
    expect(wrapper.vm.tela).toBe('codigo');
    expect(wrapper.find('[data-codigo]').text()).toBe('K7QM-2XTR');
  });

  it('no celular, o número novo volta a ensinar a colar o código', async () => {
    celular.value = true;
    canais = [CANAL];
    await abrir({ voltou: true });
    wrapper.vm.levar({ ir: 'aviso', numero: '' });
    wrapper.vm.levar({ ir: 'numero', numero: '' });
    await flushPromises();
    WahaInboxAPI.create.mockImplementation(async () => {
      canais = [...canais, { ...CANAL, id: 43 }];
      return { data: { id: 43, name: 'x', existing: false } };
    });
    await digitarOutroNumero('+5541999880143');
    expect(fala()).toContain('Copie o código e cole');
  });

  it('o oficial que chega depois de outro conectar não troca a tela', async () => {
    await abrir();
    await digitarOutroNumero(NUMERO);
    conexao.status.value = 'connected';
    await flushPromises();
    canais = [...canais, OFICIAL];
    await conectarPeloFacebook(50);
    await flushPromises();
    expect(PrimeirosPassosAPI.pedir).toHaveBeenCalledWith('conectou', {
      caixa: 50,
    });
    await tocar('Ver minhas conversas');
    expect(empurrar.mock.calls.at(-1)[0].params.inbox_id).toBe(42);
  });

  it('canal que já existia antes nunca é apagado', async () => {
    canais = [CANAL];
    await abrir();
    await tocar('WhatsApp oficial');
    canais = [...canais, OFICIAL];
    await conectarPeloFacebook(50);
    await flushPromises();
    expect(wrapper.text()).toContain('WhatsApp conectado');
    expect(apagar).not.toHaveBeenCalled();
  });

  describe('o oficial', () => {
    beforeEach(() => {
      canais = [CANAL];
    });

    it('sem o Facebook, leva a quem já tem o número na Meta ou na Twilio', async () => {
      temFacebook.value = false;
      await abrir();
      await tocar('WhatsApp oficial');
      expect(wrapper.text()).toContain('Onde está o seu número?');
    });

    // A cena do número já está em pé há um tempo: o toque é nela.
    const leuACena = () => {
      const agora = Date.now();
      vi.spyOn(Date, 'now').mockReturnValue(agora + 1000);
    };
    afterEach(() => vi.mocked(Date.now).mockRestore?.());

    it('clicou duas vezes para chegar ao número: não cai no oficial', async () => {
      canais = [];
      await abrir();
      await tocar('WhatsApp oficial');
      expect(wrapper.find('input').exists()).toBe(true);
      leuACena();
      await tocar('WhatsApp oficial');
      expect(wrapper.text()).toContain('Entre com o Facebook da empresa');
    });

    it('escolheu o oficial com o código ainda em preparo: fica no oficial', async () => {
      canais = [];
      let terminar;
      WahaInboxAPI.create.mockReturnValue(
        new Promise(resolve => {
          terminar = resolve;
        })
      );
      await abrir();
      await digitarOutroNumero(NUMERO);
      leuACena();
      await tocar('WhatsApp oficial');
      canais = [CANAL];
      terminar({ data: { id: 42, name: NUMERO, existing: false } });
      await flushPromises();
      expect(wrapper.text()).toContain('Entre com o Facebook da empresa');
      await tocar('Voltar para o QR Code');
      expect(wrapper.find('[data-qr]').exists()).toBe(true);
    });

    it('trocou de ideia e digitou outro número: vale o último', async () => {
      canais = [];
      const respostas = [];
      WahaInboxAPI.create.mockImplementation(
        () =>
          new Promise(resolve => {
            respostas.push(resolve);
          })
      );
      await abrir();
      await digitarOutroNumero(NUMERO);
      leuACena();
      await tocar('WhatsApp oficial');
      await tocar('Voltar para o número');
      await digitarOutroNumero('+5541999880143');
      expect(WahaInboxAPI.create).toHaveBeenCalledTimes(2);

      respostas[0]({ data: { id: 42, name: NUMERO, existing: false } });
      await flushPromises();
      expect(wrapper.find('input').exists()).toBe(true);

      const outro = {
        ...CANAL,
        id: 43,
        waha_phone_number: '+5541999880143',
      };
      canais = [CANAL, outro];
      respostas[1]({ data: { id: 43, name: 'b', existing: false } });
      await flushPromises();
      expect(wrapper.find('[data-qr]').exists()).toBe(true);
    });

    it('dá para escolher antes de dizer o número', async () => {
      canais = [];
      await abrir();
      leuACena();
      await tocar('WhatsApp oficial');
      expect(wrapper.text()).toContain('Entre com o Facebook da empresa');
      await tocar('Voltar para o número');
      expect(wrapper.find('input').exists()).toBe(true);
    });

    it('canal desta conta que parou não aparece como conectado', async () => {
      await abrir();
      await tocar('WhatsApp oficial');
      const parado = { ...OFICIAL, reauthorization_required: true };
      canais = [...canais, parado];
      facebook.canalDoNumero.value = parado;
      facebook.estado.value = 'repetido';
      await flushPromises();
      expect(wrapper.text()).not.toContain('WhatsApp conectado');
      expect(empurrar).toHaveBeenCalledWith(
        expect.objectContaining({ name: 'settings_inbox_show' })
      );
    });

    it('o socorro da janela só aparece depois da espera', async () => {
      await abrir();
      await tocar('WhatsApp oficial');
      facebook.estado.value = 'janela';
      await flushPromises();
      const socorro = () =>
        wrapper
          .findAll('button')
          .find(cada => cada.text() === 'Não estou vendo a janela')
          .classes();
      expect(socorro()).toContain('invisible');
      facebook.naoVeAJanela.value = true;
      await flushPromises();
      expect(socorro()).not.toContain('invisible');
    });

    it.each([
      ['janela', 'Termine na janela do Facebook'],
      ['conectando', 'Conectando o número'],
      ['conferindo', 'Conferindo se o número entrou'],
      ['fechou', 'A janela do Facebook fechou'],
      ['falhou', 'O Facebook não liberou o número'],
      ['nao-confirmou', 'Vamos tentar de novo'],
      ['nao-terminou', 'Vamos tentar de novo'],
      ['repetido', 'já está em uso'],
    ])('%s: %s', async (estado, titulo) => {
      await abrir();
      await tocar('WhatsApp oficial');
      facebook.numeroRepetido.value = NUMERO;
      facebook.estado.value = estado;
      await flushPromises();
      expect(wrapper.text()).toContain(titulo);
      expect(fala()).toBeTruthy();
    });

    it('número que já é canal desta conta segue com ele, sem avisar', async () => {
      await abrir();
      await tocar('WhatsApp oficial');
      canais = [...canais, OFICIAL];
      facebook.canalDoNumero.value = OFICIAL;
      facebook.estado.value = 'repetido';
      await flushPromises();
      expect(wrapper.text()).toContain('WhatsApp conectado');
    });

    it('o Facebook que não abre devolve ao QR Code e diz por quê', async () => {
      await abrir();
      await tocar('WhatsApp oficial');
      facebook.estado.value = 'sem-facebook';
      await flushPromises();
      expect(wrapper.find('[data-qr]').exists()).toBe(true);
      expect(fala()).toContain('O Facebook não abriu agora');
    });

    it('cadastro pela metade: termina no mesmo canal', async () => {
      canais = [
        {
          ...OFICIAL,
          reauthorization_required: true,
          provider_config: { source: 'embedded_signup' },
        },
      ];
      await abrir();
      await tocar('Terminar o cadastro');
      expect(facebook.conectar).toHaveBeenCalledWith(50);
    });

    it('dados da Meta ou Twilio: abre o formulário e lembra de voltar', async () => {
      await abrir();
      await tocar('WhatsApp oficial');
      await tocar('Conectar de outro jeito');
      await tocar('Meu número é da Twilio');
      expect(empurrar).toHaveBeenCalledWith(
        expect.objectContaining({
          name: 'settings_inboxes_page_channel',
          query: { provider: 'twilio' },
        })
      );
      expect(veioDoGuia(7)).toBe(true);
    });

    it('na Twilio, o "oi" não chegou: volta ao endereço do canal, e de lá ao Guia', async () => {
      canais = [
        {
          id: 51,
          name: 'Vendas',
          channel_type: 'Channel::TwilioSms',
          medium: 'whatsapp',
          phone_number: NUMERO,
        },
      ];
      await abrir();
      expect(veioDoGuia(7)).toBe(false);
      wrapper.findComponent({ name: 'PrimeiraResposta' }).vm.$emit('naoChegou');
      expect(empurrar).toHaveBeenCalledWith({
        name: 'settings_inboxes_pronto',
        params: { accountId: 7, inbox_id: 51 },
        query: { nao_chegou: '1' },
      });
      expect(veioDoGuia(7)).toBe(true);
    });

    it('tinha saído de um agente para conectar: o fim da jornada é aqui, e não nele', async () => {
      guardarVolta({ conta: 7, passo: 'conectar', id: 5, nome: 'Clara' });
      await abrir();
      await tocar('WhatsApp oficial');
      await tocar('Conectar de outro jeito');
      await tocar('Meu número é da Twilio');
      expect(lerVolta({ conta: 7, passo: 'conectar' })).toBeNull();
    });
  });

  describe('pediu falando', () => {
    it('leva para o mesmo lugar do toque', async () => {
      canais = [CANAL];
      await abrir();
      expect(wrapper.vm.tela).toBe('qr');
      wrapper.vm.levar({ ir: 'codigo', numero: '' });
      await flushPromises();
      expect(wrapper.vm.tela).toBe('codigo');
      wrapper.vm.levar({ ir: 'apagar', numero: '' });
      await flushPromises();
      expect(wrapper.text()).toContain('Não apague o WhatsApp');
    });

    it('disse o número: o código já vem', async () => {
      await abrir();
      wrapper.vm.levar({ ir: 'numero', numero: NUMERO });
      await flushPromises();
      expect(wrapper.find('[data-qr]').exists()).toBe(true);
    });
  });
});
