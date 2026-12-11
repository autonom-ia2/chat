import { mount, flushPromises } from '@vue/test-utils';
import { createStore } from 'vuex';
import { nextTick, ref } from 'vue';
import TelaDoQr from '../TelaDoQr.vue';
import ConectarPeloQr from '../ConectarPeloQr.vue';
import ApagarCanalDialogDeVerdade from '../../ApagarCanalDialog.vue';
import { CANAL, criarLoja, destino, global } from './apoio';

// #3651 — Conectar, parte 2: o QR Code dentro da jornada. A lógica da conexão é a da aba Conexão (testada em
// settingsPage/specs/ConnectionPage.spec.js); aqui, cada estado dela tem uma tela com saída, e nenhuma diz "caixa".

vi.mock('vue-i18n', async () => {
  const { traduzir } = await import('./apoio');
  return { useI18n: () => ({ t: traduzir, locale: { value: 'pt_BR' } }) };
});

const { rota, push, replace, conexao } = vi.hoisted(() => ({
  rota: {
    name: 'settings_inboxes_conectar',
    params: { accountId: '7', inbox_id: '42' },
    query: {},
  },
  push: vi.fn(),
  replace: vi.fn(),
  conexao: {},
}));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push, replace }),
}));
vi.mock('../../../settingsPage/useConexaoPorQr', () => ({
  useConexaoPorQr: () => conexao,
}));

const acoes = [
  'tapReconnect',
  'connectOtherNumber',
  'connectSameNumber',
  'cancelChoice',
  'requestCode',
  'openOther',
  'tryAgainBlocked',
];
// O estado de uma conexão recém-criada, com o QR Code na tela; cada teste muda o que precisa.
const novaConexao = (mudancas = {}) => {
  const base = {
    status: 'awaiting_scan',
    connectedNumber: '',
    inboxNumber: '+55 11 90000-0001',
    isExpired: false,
    isStopped: false,
    isBlocked: false,
    isFinishing: false,
    lostAccess: false,
    connected: false,
    wrongPhone: false,
    problem: '',
    isReconnecting: false,
    noAnswer: false,
    ban: null,
    canChangeNumber: true,
    askNames: [],
    otherPerson: null,
    blockReason: '',
    otherInbox: null,
    canOpenOther: false,
    isShowingCode: false,
    pairingCode: '',
    askingCode: false,
    showCode: false,
    isQrLate: false,
    canUseCode: true,
    stuckAlone: false,
    stalled: false,
    codeFailed: false,
    qrDataUrl: 'data:image/png;base64,QR',
    otherNumber: false,
    sameNumber: false,
    timeLeft: '0:48',
    ...mudancas,
  };
  Object.keys(conexao).forEach(chave => delete conexao[chave]);
  Object.entries(base).forEach(([chave, valor]) => {
    conexao[chave] = ref(valor);
  });
  acoes.forEach(acao => {
    conexao[acao] = vi.fn();
  });
};

const estado = { flag: true, caixas: [CANAL] };
const buscarCanais = vi.fn(() => true);
const apagar = { abrir: vi.fn() };
const ApagarCanalDialog = {
  emits: ['apagou'],
  setup(_, { expose }) {
    expose({ abrir: apagar.abrir });
  },
  template: '<button data-apagou @click="$emit(\'apagou\', 42)" />',
};
const BloqueioDoWhatsapp = {
  props: { noCanal: Boolean, numero: String, ate: Number },
  emits: ['trocar', 'antigo'],
  template: '<div data-bloqueio :data-no-canal="noCanal" />',
};

const montar = (mudancas, componente = TelaDoQr) => {
  novaConexao(mudancas);
  return mount(componente, {
    props: componente === TelaDoQr ? { inbox: CANAL } : {},
    global: global(criarLoja(estado, { 'inboxes/get': buscarCanais }), {
      ApagarCanalDialog,
      BloqueioDoWhatsapp,
    }),
  });
};
const tela = wrapper =>
  wrapper.find('[data-tela-do-qr]').attributes('data-tela');
const QUEM_ATENDE = {
  name: 'settings_inboxes_quem_atende',
  params: { accountId: '7', inbox_id: '42' },
  query: {},
};

describe('TelaDoQr', () => {
  beforeEach(() => {
    estado.caixas = [CANAL];
    estado.flag = true;
    estado.endereco = '';
    rota.query = {};
    replace.mockClear();
    push.mockClear();
    buscarCanais.mockClear();
    apagar.abrir.mockClear();
  });

  it('mostra o QR Code com os passos, o canal no topo e o "voltar" para a lista (o formulário criaria outro canal)', () => {
    const wrapper = montar();
    expect(tela(wrapper)).toBe('qr');
    expect(wrapper.find('h1').text()).toBe(
      'Agora, leia o QR Code com o celular'
    );
    expect(wrapper.find('[data-canal-da-jornada]').text()).toContain(
      'Canal Vendas'
    );
    expect(wrapper.find('[data-qr-code] img').attributes('alt')).toBe(
      'QR Code para ler com o WhatsApp do celular'
    );
    expect(wrapper.find('[data-qr-code]').text()).toContain(
      'Tempo para ler: cerca de 0:48'
    );
    expect(wrapper.find('[data-passos]').text()).toContain(
      'Pegue o celular do número +55 11 90000-0001'
    );
    expect(destino(wrapper.find('[data-voltar]')).name).toBe(
      'settings_inbox_list'
    );
    expect(wrapper.text()).not.toContain('caixa');
  });

  it('quando o celular lê, atualiza a lista de canais e avança sozinha para Quem atende', async () => {
    const wrapper = montar();
    conexao.status.value = 'connected';
    conexao.connected.value = true;
    await flushPromises();
    expect(tela(wrapper)).toBe('conectou');
    expect(buscarCanais).toHaveBeenCalled();
    expect(replace).toHaveBeenCalledWith(QUEM_ATENDE);
  });

  it('quem escolheu agente de IA leva a escolha para a próxima tela', async () => {
    rota.query = { ia: '1' };
    montar({ connected: true });
    await flushPromises();
    expect(replace.mock.calls[0][0].query).toEqual({ ia: '1' });
  });

  it('no pé, as duas saídas de quem não vai ler agora: seguir a jornada ou pedir para apagar o canal', async () => {
    const wrapper = montar();
    expect(destino(wrapper.find('[data-ler-depois]'))).toEqual(QUEM_ATENDE);
    await wrapper.find('[data-numero-errado]').trigger('click');
    expect(wrapper.emitted('apagar')).toHaveLength(1);
  });

  it('quem sai da tela enquanto a lista de canais chega não é puxado para Quem atende', async () => {
    let chegou;
    buscarCanais.mockImplementationOnce(
      () =>
        new Promise(resolve => {
          chegou = resolve;
        })
    );
    const wrapper = montar();
    conexao.connected.value = true;
    await nextTick();
    // O botão é a reserva de quem espera a lista.
    expect(destino(wrapper.find('[data-seguir]'))).toEqual(QUEM_ATENDE);
    wrapper.unmount();
    chegou(true);
    await flushPromises();
    expect(replace).not.toHaveBeenCalled();
  });

  it('quem está no próprio celular do número conecta com um código para digitar', async () => {
    const wrapper = montar();
    const aviso = wrapper.find('[data-mesmo-celular]');
    expect(aviso.text()).toContain('Este WhatsApp está neste mesmo celular?');
    await aviso.find('[data-usar-codigo]').trigger('click');
    expect(conexao.requestCode).toHaveBeenCalled();

    const comCodigo = montar({ isShowingCode: true, pairingCode: 'K7QM-2XTR' });
    expect(tela(comCodigo)).toBe('codigo');
    expect(comCodigo.find('h1').text()).toBe('Digite este código no WhatsApp');
    expect(comCodigo.find('[data-pairing-code]').text()).toBe('K7QM-2XTR');
    await comCodigo.find('[data-voltar-ao-qr]').trigger('click');
    expect(conexao.showCode.value).toBe(false);
  });

  it('código que não pôde ser gerado: diz isso e deixa o QR Code como caminho', () => {
    const wrapper = montar({ codeFailed: true });
    expect(wrapper.find('[data-mesmo-celular]').text()).toContain(
      'Não deu para gerar o código'
    );
    expect(wrapper.find('[data-usar-codigo]').exists()).toBe(false);
    expect(wrapper.find('[data-qr-code]').exists()).toBe(true);
  });

  it('QR Code vencido: um botão principal, e as saídas de quem não vai ler agora continuam no pé', async () => {
    const wrapper = montar({ status: 'failed', isExpired: true });
    expect(tela(wrapper)).toBe('venceu');
    expect(wrapper.text()).toContain('O QR Code venceu');
    expect(destino(wrapper.find('[data-ler-depois]'))).toEqual(QUEM_ATENDE);
    expect(wrapper.find('[data-numero-errado]').exists()).toBe(true);
    await wrapper.find('[data-mostrar-qr]').trigger('click');
    expect(conexao.tapReconnect).toHaveBeenCalled();
  });

  it('celular errado que não ficou conectado: pede o celular do número e mostra outro QR Code', async () => {
    const wrapper = montar({
      status: 'failed',
      isExpired: true,
      wrongPhone: true,
    });
    expect(tela(wrapper)).toBe('celular-errado');
    expect(wrapper.text()).toContain(
      'Pegue o celular do número +55 11 90000-0001'
    );
    await wrapper.find('[data-mostrar-outro]').trigger('click');
    expect(conexao.tapReconnect).toHaveBeenCalled();
  });

  it('outro número ficou conectado: mostra os dois, conserta ou segue se foi de propósito, sem avançar sozinha', async () => {
    const wrapper = montar({
      status: 'connected',
      connected: true,
      wrongPhone: true,
      connectedNumber: '+55 11 90000-0002',
    });
    await flushPromises();
    expect(tela(wrapper)).toBe('outro-numero');
    // O topo diz o que aconteceu, não "Vamos conectar".
    expect(wrapper.find('h1').text()).toBe('Outro número conectou');
    expect(replace).not.toHaveBeenCalled();
    const numeros = wrapper.find('[data-os-dois-numeros]').text();
    expect(numeros).toContain('+55 11 90000-0002');
    expect(numeros).toContain('+55 11 90000-0001');
    expect(destino(wrapper.find('[data-de-proposito]'))).toEqual(QUEM_ATENDE);
    await wrapper.find('[data-conectar-certo]').trigger('click');
    expect(conexao.tapReconnect).toHaveBeenCalled();
  });

  it('conectando que demora: espera dizendo o que acontece; passou do tempo, oferece recomeçar e a ajuda', async () => {
    const esperando = montar({ status: 'connecting', isFinishing: true });
    expect(tela(esperando)).toBe('esperando');
    expect(esperando.text()).toContain('Conectando');
    expect(esperando.find('[data-recomecar]').exists()).toBe(false);
    // O celular já leu: apagar o canal ou sair agora desfaria a leitura.
    expect(esperando.find('[data-outras-saidas]').exists()).toBe(false);

    const demorou = montar({
      status: 'connecting',
      isFinishing: true,
      stalled: true,
    });
    expect(demorou.text()).toContain('Está demorando mais que o normal');
    expect(demorou.find('[data-pedir-ajuda]').exists()).toBe(true);
    await demorou.find('[data-recomecar]').trigger('click');
    expect(conexao.tapReconnect).toHaveBeenCalled();
  });

  it('número bloqueado pelo WhatsApp: o aviso de bloqueio na versão "canal", e a jornada pode seguir', () => {
    const wrapper = montar({ ban: { until: 1, cause: null, released: false } });
    expect(tela(wrapper)).toBe('bloqueado');
    expect(wrapper.find('[data-bloqueio]').attributes('data-no-canal')).toBe(
      'true'
    );
    expect(wrapper.find('[data-qr-code]').exists()).toBe(false);
    expect(destino(wrapper.find('[data-seguir]'))).toEqual(QUEM_ATENDE);
  });

  it.each([
    ['sistema-fora', { problem: 'engine' }, 'sistema de conexão não respondeu'],
    ['nao-deu', { problem: 'failed' }, 'Não conseguimos preparar o QR Code'],
  ])(
    'a conexão caiu do nosso lado (%s): tenta sozinha, deixa tentar agora, seguir a jornada e pedir ajuda',
    async (nome, mudancas, titulo) => {
      const wrapper = montar(mudancas);
      expect(tela(wrapper)).toBe(nome);
      expect(wrapper.text()).toContain(titulo);
      expect(wrapper.text()).toContain('O canal continua criado.');
      expect(destino(wrapper.find('[data-seguir]'))).toEqual(QUEM_ATENDE);
      expect(wrapper.find('[data-pedir-ajuda]').exists()).toBe(true);
      await wrapper.find('[data-tentar-agora]').trigger('click');
      expect(conexao.tapReconnect).toHaveBeenCalled();
    }
  );

  it.each([
    [
      'preparando',
      { status: 'preparing' },
      'Você não precisa fazer nada agora',
    ],
    ['nosso-lado', { status: 'engine_issue' }, 'O problema é do nosso lado'],
  ])(
    'espera sem nada a fazer (%s): a jornada segue enquanto isso',
    (nome, mudancas, titulo) => {
      const wrapper = montar(mudancas);
      expect(tela(wrapper)).toBe(nome);
      expect(wrapper.text()).toContain(titulo);
      expect(destino(wrapper.find('[data-seguir]'))).toEqual(QUEM_ATENDE);
    }
  );

  it('número preso em outro canal da conta: abre o outro canal ou apaga este', async () => {
    const wrapper = montar({
      status: 'blocked',
      isBlocked: true,
      blockReason: 'same_account',
      otherInbox: { id: 9, name: 'Loja Centro' },
      canOpenOther: true,
    });
    expect(wrapper.find('[data-preso="same_account"]').text()).toContain(
      'Este número já está no canal Loja Centro'
    );
    await wrapper.find('[data-abrir-outro]').trigger('click');
    expect(conexao.openOther).toHaveBeenCalled();
    // O canal novo não fica sobrando: o próprio aviso deixa apagar, e a jornada pode seguir.
    await wrapper.find('[data-apagar-este]').trigger('click');
    expect(wrapper.emitted('apagar')).toHaveLength(1);
    // Seguir a jornada com este canal não leva a lugar nenhum: o número é do outro canal.
    expect(wrapper.find('[data-seguir]').exists()).toBe(false);
    expect(wrapper.find('[data-outras-saidas]').exists()).toBe(false);
  });

  it('número preso em outra conta ou em outro sistema: confere de novo ou pede ajuda à equipe', async () => {
    const outraConta = montar({
      status: 'blocked',
      isBlocked: true,
      blockReason: 'other_account',
    });
    await outraConta.find('[data-ja-apaguei]').trigger('click');
    expect(conexao.tryAgainBlocked).toHaveBeenCalled();
    expect(outraConta.find('[data-pedir-ajuda]').exists()).toBe(true);

    const fora = montar({
      status: 'blocked',
      isBlocked: true,
      blockReason: 'outside',
    });
    expect(fora.find('[data-preso="outside"]').text()).toContain(
      'só o nosso suporte consegue soltar'
    );
    expect(fora.find('[data-pedir-ajuda]').exists()).toBe(true);

    const semMotivo = montar({ status: 'blocked', isBlocked: true });
    expect(semMotivo.find('[data-preso="nao-confere"]').exists()).toBe(true);
    expect(semMotivo.find('[data-pedir-ajuda]').exists()).toBe(true);
  });

  it('QR Code que não chega: o código resolve sem ele; sem número no canal, outro QR Code e a ajuda', async () => {
    const comCodigo = montar({ qrDataUrl: '', isQrLate: true });
    expect(tela(comCodigo)).toBe('qr-demorando');
    await comCodigo.find('[data-usar-codigo]').trigger('click');
    expect(conexao.requestCode).toHaveBeenCalled();

    const semCodigo = montar({
      qrDataUrl: '',
      stuckAlone: true,
      canUseCode: false,
    });
    expect(tela(semCodigo)).toBe('qr-demorando');
    expect(semCodigo.find('[data-usar-codigo]').exists()).toBe(false);
    expect(semCodigo.find('[data-mostrar-outro]').exists()).toBe(true);
    expect(semCodigo.find('[data-pedir-ajuda]').exists()).toBe(true);
  });

  it('sem resposta, conexão parada, outra pessoa conectando e acesso perdido: cada um com a sua saída', () => {
    const semResposta = montar({ noAnswer: true });
    expect(tela(semResposta)).toBe('sem-resposta');
    expect(semResposta.find('[data-mostrar-qr]').exists()).toBe(true);

    const parada = montar({
      status: 'disconnected',
      isExpired: true,
      isStopped: true,
    });
    expect(tela(parada)).toBe('nao-conectado');
    expect(parada.text()).toContain('O WhatsApp ainda não está conectado');
    expect(parada.find('[data-ler-depois]').exists()).toBe(true);

    const outraPessoa = montar({ otherPerson: 'Bruno' });
    expect(outraPessoa.text()).toContain(
      'Bruno está conectando este WhatsApp agora'
    );
    expect(destino(outraPessoa.find('[data-seguir]'))).toEqual(QUEM_ATENDE);

    const semAcesso = montar({ lostAccess: true });
    expect(tela(semAcesso)).toBe('sem-acesso');
    // Sem caminho para os outros passos, o trilho não promete "Passo 1 de 3".
    expect(semAcesso.find('[data-trilho]').exists()).toBe(false);
    expect(semAcesso.find('h1').text()).toBe(
      'Você não pode mais abrir este canal'
    );
    expect(destino(semAcesso.find('a[data-to]:not([data-voltar])')).name).toBe(
      'settings_inbox_list'
    );
  });
});

describe('ConectarPeloQr', () => {
  beforeEach(() => {
    estado.flag = true;
    replace.mockClear();
    buscarCanais.mockClear();
  });

  it('com o canal em mãos, mostra a tela do QR Code', () => {
    estado.caixas = [CANAL];
    expect(tela(montar({}, ConectarPeloQr))).toBe('qr');
  });

  it('"Digitou o número errado?" abre o diálogo de apagar; apagou, volta para o número', async () => {
    estado.caixas = [CANAL];
    const wrapper = montar({}, ConectarPeloQr);
    await wrapper.find('[data-numero-errado]').trigger('click');
    // O servidor não disse que este canal está sem conversa: a janela é a completa, com o que vai junto.
    expect(apagar.abrir).toHaveBeenCalledWith(CANAL, null, {
      recomecar: false,
    });

    // Nunca conectou e não tem conversa: a janela curta, de quem só digitou o número errado.
    const novo = { ...CANAL, waha_nunca_conectada: true };
    const numeroErradoNoCanalNovo = async (semConversas, recomecar) => {
      const canal = { ...novo, waha_sem_conversas: semConversas };
      estado.caixas = [canal];
      apagar.abrir.mockClear();
      await montar({}, ConectarPeloQr)
        .find('[data-numero-errado]')
        .trigger('click');
      expect(apagar.abrir).toHaveBeenCalledWith(canal, null, { recomecar });
    };
    await numeroErradoNoCanalNovo(true, true);
    await numeroErradoNoCanalNovo(false, false);
    estado.caixas = [CANAL];
    await wrapper.find('[data-apagou]').trigger('click');
    expect(replace).toHaveBeenCalledWith({
      name: 'settings_inboxes_page_channel',
      params: { accountId: '7', sub_page: 'whatsapp_api' },
    });
  });

  it('com o diálogo de verdade: o canal sai da lista, a tela do QR Code some e a pessoa volta para o número mesmo assim', async () => {
    novaConexao();
    const loja = createStore({
      state: { caixas: [CANAL] },
      getters: {
        'accounts/isFeatureEnabledonAccount': () => () => true,
        'accounts/getAccount': () => () => ({ id: 7, features: {} }),
        'inboxes/getInbox': state => id =>
          state.caixas.find(caixa => caixa.id === Number(id)) || {},
        'globalConfig/get': () => ({}),
        getCurrentUser: () => ({ id: 1, name: 'Ana' }),
      },
      mutations: {
        apagar: (state, id) => {
          state.caixas = state.caixas.filter(caixa => caixa.id !== id);
        },
      },
      actions: {
        'inboxes/get': () => true,
        'inboxes/delete': ({ commit }, id) => commit('apagar', id),
      },
    });
    const wrapper = mount(ConectarPeloQr, {
      global: global(loja, {
        ApagarCanalDialog: ApagarCanalDialogDeVerdade,
        BloqueioDoWhatsapp,
        Dialog: {
          emits: ['confirm'],
          setup(_, { expose }) {
            expose({ open: () => {}, close: () => {} });
          },
          template:
            '<div><slot /><button data-confirmar-apagar @click="$emit(\'confirm\')" /></div>',
        },
      }),
    });
    await wrapper.find('[data-numero-errado]').trigger('click');
    await wrapper
      .find('div[data-apagar-canal] input[type="checkbox"]')
      .setValue(true);
    await wrapper.find('[data-confirmar-apagar]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-tela-do-qr]').exists()).toBe(false);
    expect(replace).toHaveBeenCalledWith({
      name: 'settings_inboxes_page_channel',
      params: { accountId: '7', sub_page: 'whatsapp_api' },
    });
    // Enquanto a tela troca, nada de "Não achamos este canal".
    expect(wrapper.find('[data-canal-nao-achado]').exists()).toBe(false);
  });

  it('no F5, a busca dos canais falhou: diz isso e tenta de novo, sem chamar de "canal não achado"', async () => {
    estado.caixas = [];
    buscarCanais.mockReturnValueOnce(false);
    const wrapper = montar({}, ConectarPeloQr);
    await flushPromises();
    expect(wrapper.find('[data-canal-nao-achado]').exists()).toBe(false);
    const aviso = wrapper.find('[data-canal-nao-abriu]');
    expect(aviso.text()).toContain('Não deu para abrir o canal agora');
    await aviso.find('[data-abrir-de-novo]').trigger('click');
    await flushPromises();
    expect(buscarCanais).toHaveBeenCalledTimes(2);
    expect(wrapper.find('[data-canal-nao-achado]').exists()).toBe(true);
  });

  it('no F5 busca os canais; canal que não existe mais tem o caminho de volta para a lista', async () => {
    estado.caixas = [];
    const wrapper = montar({}, ConectarPeloQr);
    expect(wrapper.find('[data-buscando-canal]').exists()).toBe(true);
    await flushPromises();
    expect(buscarCanais).toHaveBeenCalled();
    const aviso = wrapper.find('[data-canal-nao-achado]');
    expect(aviso.text()).toContain('Não achamos este canal');
    expect(destino(aviso.find('a')).name).toBe('settings_inbox_list');
  });

  it('com a flag desligada, a tela não existe: vai para as configurações do canal', async () => {
    estado.caixas = [CANAL];
    estado.flag = false;
    montar({}, ConectarPeloQr);
    await flushPromises();
    expect(replace).toHaveBeenCalledWith({
      name: 'settings_inbox_show',
      params: { accountId: 7, inboxId: 42 },
    });
  });
});
