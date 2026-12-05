import { mount, flushPromises } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import WhatsappApi from '../WhatsappApi.vue';

const { create, replace, dispatch } = vi.hoisted(() => ({
  create: vi.fn(),
  replace: vi.fn(),
  dispatch: vi.fn(),
}));

vi.mock('dashboard/api/wahaInbox', () => ({ default: { create } }));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
}));
vi.mock('vue-router', () => ({
  useRouter: () => ({ replace, push: vi.fn() }),
}));

const i18n = createI18n({ legacy: false, locale: 'en', missingWarn: false });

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
      expect(replace).toHaveBeenCalled();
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
