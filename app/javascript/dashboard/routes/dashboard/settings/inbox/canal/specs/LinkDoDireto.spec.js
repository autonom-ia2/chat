// #4012 — o cartão "Seu link do Direct" dentro de "Trazer conversas": copiar, baixar o QR Code, mudar a mensagem de quem chega
// por ele, o @ que mudou e o que acontece quando algo não dá.
import { mount, flushPromises } from '@vue/test-utils';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import InboxesAPI from 'dashboard/api/inboxes';
import { qrPngBlob } from '../../../booking/bookingQrFile';
import TrazerConversas from '../TrazerConversas.vue';

withFullI18n('pt_BR');

const guardas = vi.hoisted(() => ({ sair: null }));
const alerta = vi.hoisted(() => vi.fn());
vi.mock('vue-router', () => ({
  useRoute: () => ({ params: { accountId: 1 } }),
  useRouter: () => ({ push: vi.fn() }),
  onBeforeRouteLeave: guarda => {
    guardas.sair = guarda;
  },
  onBeforeRouteUpdate: () => {},
}));
vi.mock('dashboard/composables', () => ({ useAlert: alerta }));
vi.mock('shared/helpers/clipboard', () => ({ copyTextToClipboard: vi.fn() }));
vi.mock('../../../booking/bookingQrFile', () => ({
  qrPngBlob: vi.fn(),
  qrFileName: nome => `qr-${nome}.png`,
}));
vi.mock('dashboard/api/inboxes', () => ({
  default: {
    perguntasDoInstagram: vi.fn(),
    conferirPerguntasDoInstagram: vi.fn(),
    linkDoInstagram: vi.fn(),
    salvarMensagemDoLink: vi.fn(),
    copiouLinkDoInstagram: vi.fn(),
    trocouLinkDoInstagram: vi.fn(),
  },
}));

const URL_DO_LINK = 'https://ig.me/m/lojaexemplo?ref=c2y-abc';
const link = (campos = {}) => ({
  endereco: 'ig.me/m/lojaexemplo',
  url: URL_DO_LINK,
  antigo: null,
  mensagem: 'Oi! Que bom que você veio.',
  chegadas: 0,
  agente: 'Clara',
  ...campos,
});
const perguntas = (campos = {}) => ({
  estado: 'publicada',
  no_instagram: ['Tem vaga?'],
  daqui: ['Tem vaga?'],
  de_antes: [],
  sugestao: [],
  origem: 'dono',
  recusas: 0,
  falta_escrever: false,
  agente: { nome: 'Clara', escreve: true, da_para_ter: false },
  pode_escrever: true,
  leitura: 'ok',
  ...campos,
});

const montar = async ({
  dados = link(),
  dasPerguntas = perguntas(),
  permissoes = ['administrator'],
  caixa = {},
} = {}) => {
  InboxesAPI.conferirPerguntasDoInstagram.mockResolvedValue({
    data: dasPerguntas,
  });
  InboxesAPI.perguntasDoInstagram.mockResolvedValue({ data: dasPerguntas });
  if (dados) InboxesAPI.linkDoInstagram.mockResolvedValue({ data: dados });
  else InboxesAPI.linkDoInstagram.mockRejectedValueOnce(new Error('rede'));
  const store = createStore({
    getters: {
      getCurrentAccountId: () => 1,
      getCurrentUser: () => ({
        id: 1,
        accounts: [{ id: 1, permissions: permissoes }],
      }),
      'globalConfig/get': () => ({}),
      'accounts/getAccount': () => () => ({ id: 1, name: 'Loja Exemplo' }),
    },
  });
  store.dispatch = vi.fn();
  const wrapper = mount(TrazerConversas, {
    props: {
      inbox: {
        id: 9,
        name: 'Instagram Loja Exemplo',
        provider_name: 'lojaexemplo',
        channel_type: 'Channel::Instagram',
        ...caixa,
      },
    },
    attachTo: document.body,
    global: {
      plugins: [store],
      provide: { canalQuemMuda: 'Ana Souza' },
      stubs: {
        'router-link': { props: ['to'], template: '<a><slot /></a>' },
        TeleportWithDirection: { template: '<div><slot /></div>' },
      },
    },
  });
  await flushPromises();
  return wrapper;
};
const tocar = async (wrapper, seletor) => {
  await wrapper.find(seletor).trigger('click');
  await flushPromises();
};
const existe = (wrapper, seletor) => wrapper.find(seletor).exists();

describe('Seu link do Direct', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    HTMLDialogElement.prototype.showModal = vi.fn();
    HTMLDialogElement.prototype.close = vi.fn();
    URL.createObjectURL = vi.fn(() => 'blob:qr');
    URL.revokeObjectURL = vi.fn();
    qrPngBlob.mockResolvedValue(new Blob());
    copyTextToClipboard.mockResolvedValue();
    InboxesAPI.copiouLinkDoInstagram.mockResolvedValue({});
  });
  afterEach(() => {
    vi.useRealTimers();
    vi.resetAllMocks();
    document.body.innerHTML = '';
  });

  it('comes ready: one tap copies the whole link and says so for a moment', async () => {
    const wrapper = await montar();
    expect(wrapper.find('[data-endereco]').text()).toBe('ig.me/m/lojaexemplo');
    expect(wrapper.find('[data-mensagem]').text()).toBe(link().mensagem);
    expect(wrapper.find('[data-mensagem-do-link]').text()).toContain('Clara');

    await tocar(wrapper, '[data-copiar]');
    expect(copyTextToClipboard).toHaveBeenCalledWith(URL_DO_LINK);
    expect(InboxesAPI.copiouLinkDoInstagram).toHaveBeenCalledWith(
      9,
      'lojaexemplo'
    );
    expect(wrapper.find('[data-copiar]').text()).toBe('Copiado');
    vi.advanceTimersByTime(3000);
    await flushPromises();
    expect(wrapper.find('[data-copiar]').text()).toBe('Copiar');
  });

  it('copying the address by hand takes the whole link, with the code', async () => {
    const wrapper = await montar({
      dados: link({ antigo: 'ig.me/m/lojaantiga' }),
    });
    const setData = vi.fn();
    await wrapper
      .find('[data-endereco]')
      .trigger('copy', { clipboardData: { setData } });
    await wrapper
      .find('[data-novo]')
      .trigger('copy', { clipboardData: { setData } });
    expect(setData.mock.calls).toEqual([
      ['text/plain', URL_DO_LINK],
      ['text/plain', URL_DO_LINK],
    ]);
  });

  it('when the browser refuses to copy, shows the whole link to select', async () => {
    copyTextToClipboard.mockRejectedValue(new Error('negado'));
    const wrapper = await montar();
    await tocar(wrapper, '[data-copiar]');

    expect(wrapper.find('[data-endereco]').text()).toBe(URL_DO_LINK);
    expect(existe(wrapper, '[data-nao-copiou]')).toBe(true);
    expect(window.getSelection().toString()).toContain(URL_DO_LINK);
    expect(InboxesAPI.copiouLinkDoInstagram).not.toHaveBeenCalled();
    // Copiou à mão: também levou o link.
    await wrapper.find('[data-endereco]').trigger('copy');
    expect(InboxesAPI.copiouLinkDoInstagram).toHaveBeenCalledTimes(1);
  });

  it('downloads the QR code, and hides it when it cannot be drawn', async () => {
    let wrapper = await montar();
    const baixar = wrapper.find('[data-baixar-qr]');
    expect(baixar.attributes()).toMatchObject({
      href: 'blob:qr',
      download: 'qr-lojaexemplo.png',
    });
    expect(qrPngBlob).toHaveBeenCalledWith(URL_DO_LINK);
    await tocar(wrapper, '[data-baixar-qr]');
    expect(InboxesAPI.copiouLinkDoInstagram).toHaveBeenCalledWith(
      9,
      'lojaexemplo'
    );

    wrapper.unmount();
    qrPngBlob.mockRejectedValue(new Error('canvas'));
    wrapper = await montar();
    expect(existe(wrapper, '[data-qr-code]')).toBe(false);
    expect(existe(wrapper, '[data-copiar]')).toBe(true);
  });

  it('says what is missing while the questions are not on Instagram, and counts people after', async () => {
    let wrapper = await montar({
      dasPerguntas: perguntas({ estado: 'rascunho', no_instagram: [] }),
    });
    expect(existe(wrapper, '[data-falta]')).toBe(true);
    expect(existe(wrapper, '[data-chegadas]')).toBe(false);

    const numeros = { 0: 'Ninguém', 1: '1 pessoa já', 7: '7 pessoas já' };
    // eslint-disable-next-line no-restricted-syntax
    for (const [chegadas, texto] of Object.entries(numeros)) {
      wrapper.unmount();
      // eslint-disable-next-line no-await-in-loop
      wrapper = await montar({ dados: link({ chegadas: Number(chegadas) }) });
      expect(wrapper.find('[data-chegadas]').text()).toContain(texto);
      expect(existe(wrapper, '[data-falta]')).toBe(false);
    }
  });

  it('after a refusal, only says something is missing when no question is left there', async () => {
    const casos = { la: ['Onde fica?'], naoSabemos: null, nenhuma: [] };
    // eslint-disable-next-line no-restricted-syntax
    for (const [caso, la] of Object.entries(casos)) {
      // eslint-disable-next-line no-await-in-loop
      const wrapper = await montar({
        dasPerguntas: perguntas({
          estado: 'recusada',
          recusas: 1,
          sugestao: ['Vaga?'],
          no_instagram: la,
        }),
      });
      // eslint-disable-next-line no-await-in-loop
      await tocar(wrapper, '[data-cancelar]');
      expect(existe(wrapper, '[data-falta]')).toBe(caso === 'nenhuma');
      wrapper.unmount();
    }
  });

  it('changes the message, showing it in the preview; a failure keeps the text', async () => {
    const wrapper = await montar();
    await tocar(wrapper, '[data-mudar-mensagem]');
    const campo = wrapper.find('[data-campo-da-mensagem]');
    await campo.setValue('Bem-vindo!');
    expect(wrapper.find('[data-boas-vindas]').text()).toBe('Bem-vindo!');
    expect(wrapper.find('[data-previa-do-direto]').text()).toContain(
      'Como vê quem chega pelo link'
    );

    InboxesAPI.salvarMensagemDoLink.mockRejectedValueOnce(new Error('rede'));
    await wrapper.find('[data-mudando-mensagem]').trigger('submit');
    await flushPromises();
    expect(existe(wrapper, '[data-mensagem-nao-salvou]')).toBe(true);
    expect(campo.element.value).toBe('Bem-vindo!');

    let responder;
    InboxesAPI.salvarMensagemDoLink.mockReturnValue(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    await wrapper.find('[data-mudando-mensagem]').trigger('submit');
    // Enquanto salva, o que a pessoa digitasse se perderia.
    expect(campo.attributes('readonly')).toBeDefined();
    responder({ data: link({ mensagem: 'Bem-vindo!' }) });
    await flushPromises();
    expect(InboxesAPI.salvarMensagemDoLink).toHaveBeenLastCalledWith(
      9,
      'Bem-vindo!'
    );
    expect(existe(wrapper, '[data-mudando-mensagem]')).toBe(false);
    expect(wrapper.find('[data-mensagem]').text()).toBe('Bem-vindo!');
    expect(existe(wrapper, '[data-boas-vindas]')).toBe(false);
  });

  it('does not save an empty message, and says why', async () => {
    const wrapper = await montar();
    await tocar(wrapper, '[data-mudar-mensagem]');
    await wrapper.find('[data-campo-da-mensagem]').setValue('  ');
    expect(existe(wrapper, '[data-sem-mensagem]')).toBe(false);
    const salvar = wrapper.find('[data-salvar-mensagem]');
    expect(salvar.attributes('disabled')).toBeUndefined();
    await wrapper.find('[data-mudando-mensagem]').trigger('submit');
    expect(InboxesAPI.salvarMensagemDoLink).not.toHaveBeenCalled();
    expect(wrapper.find('[data-sem-mensagem]').attributes('role')).toBe(
      'alert'
    );
    expect(document.activeElement).toBe(
      wrapper.find('[data-campo-da-mensagem]').element
    );

    await tocar(wrapper, '[data-cancelar-mensagem]');
    expect(wrapper.find('[data-mensagem]').text()).toBe(link().mensagem);
  });

  it('asks before leaving with the message changed, and saving leaves', async () => {
    const wrapper = await montar();
    const sair = () => guardas.sair({ fullPath: '/a' }, { fullPath: '/b' });
    await tocar(wrapper, '[data-mudar-mensagem]');
    expect(sair()).toBe(true);
    await wrapper.find('[data-campo-da-mensagem]').setValue('Bem-vindo!');

    InboxesAPI.salvarMensagemDoLink.mockResolvedValue({
      data: link({ mensagem: 'Bem-vindo!' }),
    });
    const decisao = sair();
    await flushPromises();
    expect(wrapper.text()).toContain('Você mudou a mensagem e não salvou.');
    await tocar(wrapper, '[data-salvar-e-sair]');
    expect(await decisao).toBe(true);
  });

  it('warns that the @ changed until the owner says it was replaced', async () => {
    const wrapper = await montar({
      dados: link({
        endereco: 'ig.me/m/lojanova',
        antigo: 'ig.me/m/lojaexemplo',
      }),
    });
    expect(wrapper.find('[data-antigo]').text()).toBe('ig.me/m/lojaexemplo');
    expect(wrapper.find('[data-novo]').text()).toBe('ig.me/m/lojanova');
    expect(existe(wrapper, '[data-novo-nao-copiou]')).toBe(false);
    await tocar(wrapper, '[data-copiar-novo]');
    expect(existe(wrapper, '[data-arroba-mudou]')).toBe(true);

    // O navegador recusou: o aviso fica ao lado do botão tocado.
    copyTextToClipboard.mockRejectedValueOnce(new Error('sem permissão'));
    await tocar(wrapper, '[data-copiar-novo]');
    expect(existe(wrapper, '[data-novo-nao-copiou]')).toBe(true);
    expect(wrapper.find('[data-novo]').text()).toBe(URL_DO_LINK);
    expect(existe(wrapper, '[data-nao-copiou]')).toBe(false);

    InboxesAPI.trocouLinkDoInstagram.mockRejectedValueOnce(new Error('rede'));
    await tocar(wrapper, '[data-ja-troquei]');
    expect(alerta).toHaveBeenCalledTimes(1);
    expect(existe(wrapper, '[data-arroba-mudou]')).toBe(true);

    InboxesAPI.trocouLinkDoInstagram.mockResolvedValue({ data: link() });
    await tocar(wrapper, '[data-ja-troquei]');
    expect(InboxesAPI.trocouLinkDoInstagram).toHaveBeenLastCalledWith(
      9,
      'lojanova'
    );
    expect(existe(wrapper, '[data-arroba-mudou]')).toBe(false);
  });

  it('when the link does not load, or the @ is unknown, offers to try again', async () => {
    const wrapper = await montar({ dados: null });
    expect(existe(wrapper, '[data-link-nao-abriu]')).toBe(true);

    InboxesAPI.linkDoInstagram.mockResolvedValueOnce({
      data: link({ endereco: null, url: null }),
    });
    await tocar(wrapper, '[data-abrir-link-de-novo]');
    expect(existe(wrapper, '[data-link-nao-abriu]')).toBe(true);

    InboxesAPI.linkDoInstagram.mockResolvedValueOnce({ data: link() });
    await tocar(wrapper, '[data-abrir-link-de-novo]');
    expect(wrapper.find('[data-endereco]').text()).toBe('ig.me/m/lojaexemplo');
  });

  it('who can only view copies and downloads, without changing', async () => {
    const wrapper = await montar({ permissoes: ['inbox_view'] });
    expect(existe(wrapper, '[data-copiar]')).toBe(true);
    expect(existe(wrapper, '[data-baixar-qr]')).toBe(true);
    expect(existe(wrapper, '[data-mudar-mensagem]')).toBe(false);
  });

  it('with the login fallen the link stays, and is read again after logging in', async () => {
    const wrapper = await montar({ caixa: { reauthorization_required: true } });
    expect(existe(wrapper, '[data-copiar]')).toBe(true);
    expect(existe(wrapper, '[data-mudar-mensagem]')).toBe(false);

    await wrapper.setProps({
      inbox: { ...wrapper.props('inbox'), reauthorization_required: false },
    });
    await flushPromises();
    expect(InboxesAPI.linkDoInstagram).toHaveBeenCalledTimes(2);
    expect(existe(wrapper, '[data-mudar-mensagem]')).toBe(true);
  });
});
