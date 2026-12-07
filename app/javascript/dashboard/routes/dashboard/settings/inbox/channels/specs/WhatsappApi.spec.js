import { mount, flushPromises } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import WhatsappApi from '../WhatsappApi.vue';

const { create, replace, push, dispatch, getters } = vi.hoisted(() => ({
  create: vi.fn(),
  replace: vi.fn(),
  push: vi.fn(),
  dispatch: vi.fn(),
  getters: {},
}));

vi.mock('dashboard/api/wahaInbox', () => ({ default: { create } }));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  return {
    useStore: () => ({ dispatch }),
    useMapGetter: key => computed(() => getters[key]),
  };
});
vi.mock('vue-router', () => ({
  useRouter: () => ({ replace, push }),
  useRoute: () => ({ params: { accountId: 1 } }),
}));

const i18n = createI18n({
  legacy: false,
  locale: 'en',
  missingWarn: false,
  messages: {
    en: { INBOX_MGMT: { AJUDA_POR_EMAIL: { NUMERO: 'Number: {numero}' } } },
  },
});

let wrapper;
const mountPage = () => {
  wrapper = mount(WhatsappApi, {
    global: { plugins: [i18n], stubs: { PageHeader: true } },
    attachTo: document.body,
  });
  return wrapper;
};
const numero = () => wrapper.get('[data-numero-do-telefone] input');
const criar = async () => {
  await wrapper.get('form').trigger('submit');
  await flushPromises();
};

beforeAll(() => {
  Element.prototype.scrollIntoView = vi.fn();
});
beforeEach(() => {
  create.mockReset().mockResolvedValue({ data: { id: 9, name: 'Vendas' } });
  replace.mockReset();
  push.mockReset();
  getters['globalConfig/get'] = {};
});
afterEach(() => wrapper?.unmount());

// #3407 E8: celular ou fixo, do Brasil ou de outro país.
describe('WhatsappApi: criar a caixa', () => {
  it.each([
    ['fixo do Brasil', '1135551234', '+551135551234'],
    ['celular do Brasil', '11987654321', '+5511987654321'],
    ['celular de Portugal', '+351 912 345 678', '+351912345678'],
  ])(
    '%s: o número sai completo para o servidor',
    async (_caso, digitado, enviado) => {
      mountPage();
      await wrapper.get('input[type=text]').setValue('Vendas');
      await numero().setValue(digitado);
      await criar();

      expect(create).toHaveBeenCalledWith(
        expect.objectContaining({ phone: enviado, name: 'Vendas' })
      );
      // #3456: direto para a conexão, sem a tela de "caixa pronta" antes de conectar.
      expect(replace).toHaveBeenCalledWith({
        name: 'settings_inbox_show',
        params: { inboxId: 9, tab: 'connection' },
      });
    }
  );

  it('número pela metade: diz o que falta e não chama o servidor', async () => {
    mountPage();
    await wrapper.get('input[type=text]').setValue('Vendas');
    await numero().setValue('1198765');
    await criar();

    expect(create).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain('INBOX_MGMT.ADD.WHATSAPP_API.PHONE.ERROR');
  });

  it('celular antigo, sem o nono dígito: o servidor recusa e a tela diz o que conferir', async () => {
    create.mockRejectedValue({
      response: { data: { error: 'invalid_phone' } },
    });
    mountPage();
    await wrapper.get('input[type=text]').setValue('Vendas');
    await numero().setValue('1187654321');
    await criar();

    expect(useAlert).toHaveBeenCalledWith(
      'INBOX_MGMT.ADD.WHATSAPP_API.ERROR.INVALID_PHONE'
    );
    expect(replace).not.toHaveBeenCalled();
  });
});

// #3407 frente D: o número já está em uso. A tela diz onde ele está e o próximo passo, sem aviso que some.
describe('WhatsappApi: número em uso', () => {
  const tentar = async () => {
    mountPage();
    await wrapper.get('input[type=text]').setValue('Vendas');
    await numero().setValue('11987654321');
    await criar();
  };
  const emUso = () => wrapper.find('[data-em-uso]');
  const botao = texto =>
    wrapper
      .findAll('button')
      .find(item => (item.attributes('label') || item.text()).includes(texto));

  it('já tem caixa nesta conta: leva a ela em vez de dizer que criou', async () => {
    create.mockResolvedValue({
      data: { id: 7, name: 'Vendas', existing: true },
    });
    await tentar();

    expect(replace).not.toHaveBeenCalled();
    expect(emUso().attributes('data-em-uso')).toBe('this_account');
    await botao('IN_USE.OPEN').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'settings_inbox_show',
      params: { inboxId: 7, tab: 'connection' },
    });
  });

  it.each([
    ['phone_in_another_account', 'other_account', 'OTHER_ACCOUNT_TITLE'],
    ['phone_in_use_outside', 'outside', 'OUTSIDE_TITLE'],
  ])('%s: diz onde está e oferece ajuda', async (code, caso, titulo) => {
    create.mockRejectedValue({ response: { data: { error: code } } });
    await tentar();

    expect(useAlert).not.toHaveBeenCalledWith(expect.stringContaining(code));
    expect(emUso().attributes('data-em-uso')).toBe(caso);
    expect(emUso().text()).toContain(`IN_USE.${titulo}`);
    // Sem o endereço da equipe nesta instalação: a Central de Ajuda, e a tela não promete resposta por e-mail.
    expect(emUso().text()).not.toContain('IN_USE.HELP_AFTER');
    await botao('IN_USE.HELP').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'central_de_ajuda',
      params: { accountId: 1 },
    });
  });

  it('pedir ajuda com o endereço da equipe: abre o e-mail com o número digitado e diz o que fazer depois', async () => {
    getters['globalConfig/get'] = {
      whatsappConnectionHelpEmail: 'equipe@exemplo.test',
    };
    window.open = vi.fn();
    create.mockRejectedValue({
      response: { data: { error: 'phone_in_another_account' } },
    });
    await tentar();

    expect(emUso().get('[data-endereco]').text()).toBe('equipe@exemplo.test');
    expect(emUso().text()).toContain('IN_USE.HELP_AFTER');
    await emUso().get('[data-pedir-ajuda]').trigger('click');
    const [url] = window.open.mock.calls[0];
    expect(url.startsWith('mailto:equipe@exemplo.test?subject=')).toBe(true);
    expect(url).toContain(encodeURIComponent('+5511987654321'));
    expect(push).not.toHaveBeenCalled();
  });

  it('usar outro número: o aviso sai e o campo do número volta a ser o foco', async () => {
    create.mockRejectedValue({
      response: { data: { error: 'phone_in_use_outside' } },
    });
    await tentar();

    await botao('IN_USE.USE_ANOTHER').trigger('click');
    expect(emUso().exists()).toBe(false);
    expect(document.activeElement).toBe(numero().element);
  });
});
