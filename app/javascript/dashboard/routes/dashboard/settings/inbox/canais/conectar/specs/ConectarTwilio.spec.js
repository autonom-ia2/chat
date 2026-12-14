import { mount, flushPromises } from '@vue/test-utils';
import ConectarTwilio from '../ConectarTwilio.vue';
import { criarLoja, global } from './apoio';

// #3651 PR 2 — Conectar o número da Twilio: o formulário de sempre no desenho da jornada, com o telefone no campo padrão.

vi.mock('vue-i18n', async () => {
  const { traduzir } = await import('./apoio');
  return { useI18n: () => ({ t: traduzir, locale: { value: 'pt_BR' } }) };
});

const { rota, replace } = vi.hoisted(() => ({
  rota: {
    name: 'settings_inboxes_page_channel',
    params: { accountId: '7', sub_page: 'whatsapp' },
    query: { provider: 'twilio' },
  },
  replace: vi.fn(),
}));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push: vi.fn(), replace }),
}));

// O campo de telefone tem teste próprio: aqui só entrega o número completo.
const CampoDeTelefone = {
  props: ['modelValue', 'erro'],
  emits: ['update:modelValue'],
  template:
    '<input data-telefone :data-erro="erro" @input="$emit(\'update:modelValue\', $event.target.value)" />',
};

const criar = vi.fn();
const montar = async (props = {}) => {
  const wrapper = mount(ConectarTwilio, {
    props,
    global: global(criarLoja({}, { 'inboxes/createTwilioChannel': criar }), {
      CampoDeTelefone,
      PedirAjudaAEquipe: { template: '<button data-pedir-ajuda />' },
    }),
  });
  await flushPromises();
  return wrapper;
};
const preencher = async wrapper => {
  const campo = nome => wrapper.find(`[data-campo="${nome}"] input`);
  await campo('nome').setValue('Vendas');
  await wrapper.find('[data-telefone]').setValue('+5511900000003');
  await campo('account-sid').setValue('AC000');
  await campo('auth-token').setValue('segredo');
};
const enviar = async wrapper => {
  await wrapper.find('form').trigger('submit');
  await flushPromises();
};

describe('ConectarTwilio', () => {
  beforeEach(() => {
    criar.mockReset();
    replace.mockClear();
  });

  it('sem os dados, marca o que falta e não cria', async () => {
    const wrapper = await montar();
    await enviar(wrapper);
    expect(criar).not.toHaveBeenCalled();
    expect(wrapper.find('[data-falta-campo]').text()).toBe(
      'Falta preencher os campos marcados.'
    );
    expect(wrapper.find('[data-telefone]').attributes('data-erro')).toBe(
      'Digite o número completo, com o DDD.'
    );
  });

  it('cria o canal com o número completo e segue para Quem atende', async () => {
    criar.mockResolvedValue({ id: 61 });
    const wrapper = await montar();
    await preencher(wrapper);
    await enviar(wrapper);
    expect(criar).toHaveBeenCalledWith(expect.anything(), {
      twilio_channel: {
        name: 'Vendas',
        medium: 'whatsapp',
        account_sid: 'AC000',
        api_key_sid: '',
        auth_token: 'segredo',
        messaging_service_sid: '',
        phone_number: '+5511900000003',
      },
    });
    expect(replace).toHaveBeenCalledWith({
      name: 'settings_inboxes_quem_atende',
      params: { accountId: '7', inbox_id: 61 },
      query: {},
    });
  });

  it('com o Messaging Service, o número sai e entra o código do serviço', async () => {
    criar.mockResolvedValue({ id: 62 });
    const wrapper = await montar();
    await wrapper.find('[data-mais-opcoes]').trigger('click');
    await wrapper
      .find('[data-opcao="SERVICO"] input[type="checkbox"]')
      .setValue(true);
    expect(wrapper.find('[data-telefone]').exists()).toBe(false);
    const campo = nome => wrapper.find(`[data-campo="${nome}"] input`);
    await campo('nome').setValue('Vendas');
    await campo('servico').setValue('MG000');
    await campo('account-sid').setValue('AC000');
    await campo('auth-token').setValue('segredo');
    await enviar(wrapper);
    expect(criar.mock.calls[0][1].twilio_channel).toMatchObject({
      messaging_service_sid: 'MG000',
      phone_number: null,
    });
  });

  it('a Twilio recusou: o aviso fica na tela, com a resposta guardada', async () => {
    criar.mockRejectedValue({
      response: { data: { message: 'Authenticate' } },
    });
    const wrapper = await montar();
    await preencher(wrapper);
    await enviar(wrapper);
    expect(replace).not.toHaveBeenCalled();
    expect(wrapper.find('[data-nao-criou]').text()).toContain(
      'A Twilio não aceitou estes dados'
    );
    await wrapper.find('[data-ver-resposta]').trigger('click');
    expect(wrapper.find('[data-resposta]').text()).toBe('Authenticate');
  });

  it('o "voltar" leva ao Facebook quando ele existe', async () => {
    const wrapper = await montar({ comFacebook: true });
    expect(wrapper.find('[data-voltar]').text()).toBe('Entrar com o Facebook');
  });
});
