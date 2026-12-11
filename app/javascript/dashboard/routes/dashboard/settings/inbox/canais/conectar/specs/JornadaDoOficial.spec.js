import { mount, flushPromises } from '@vue/test-utils';
import QuemAtende from '../QuemAtende.vue';
import CanalPronto from '../CanalPronto.vue';
import WhatsappOficialPorta from '../WhatsappOficialPorta.vue';
import InboxMembersAPI from 'dashboard/api/inboxMembers';
import { EU, criarLoja, global } from './apoio';

// #3651 PR 2 — Quem atende e Pronto com o WhatsApp oficial, e a porta que escolhe a jornada ou as telas de sempre.

vi.mock('vue-i18n', async () => {
  const { traduzir } = await import('./apoio');
  return { useI18n: () => ({ t: traduzir, locale: { value: 'pt_BR' } }) };
});

const { rota, replace, conta, rodar, reabrir, reautorizar, prepararSdk } =
  vi.hoisted(() => ({
    rota: {
      name: 'settings_inboxes_quem_atende',
      params: { accountId: '7', inbox_id: '50' },
      query: {},
    },
    replace: vi.fn(),
    conta: { metaFora: false },
    rodar: vi.fn(),
    reabrir: vi.fn(),
    reautorizar: vi.fn(),
    prepararSdk: vi.fn(() => Promise.resolve()),
  }));
vi.mock('dashboard/composables/useWhatsappEmbeddedSignup', () => ({
  useWhatsappEmbeddedSignup: () => ({
    runEmbeddedSignup: rodar,
    reopenEmbeddedSignup: reabrir,
  }),
}));
vi.mock('dashboard/api/channel/whatsappChannel', () => ({
  default: { reauthorizeWhatsApp: reautorizar },
}));
vi.mock('../../../channels/whatsapp/utils', () => ({
  setupFacebookSdk: prepararSdk,
}));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push: vi.fn(), replace }),
}));
vi.mock('../../../channels/Whatsapp.vue', () => ({
  default: { template: '<p data-tela="antiga" />' },
}));
vi.mock('../ConectarPeloFacebook.vue', () => ({
  default: {
    props: ['foraDoAr'],
    template: '<p data-tela="facebook" :data-fora="foraDoAr" />',
  },
}));
vi.mock('../ConectarComDadosDaMeta.vue', () => ({
  default: { template: '<p data-tela="meta" />' },
}));
vi.mock('../ConectarTwilio.vue', () => ({
  default: { template: '<p data-tela="twilio" />' },
}));
vi.mock('dashboard/api/inboxMembers', () => ({
  default: { show: vi.fn(), update: vi.fn() },
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    isCloudFeatureEnabled: () => true,
    isOnChatwootCloud: { value: false },
    isMetaInboxCreationDisabled: { value: conta.metaFora },
  }),
}));

const DA_META = {
  id: 50,
  name: 'Loja WhatsApp',
  channel_type: 'Channel::Whatsapp',
  phone_number: '+5511900000004',
  provider_config: {},
};
const DA_TWILIO = {
  id: 51,
  name: 'Vendas Twilio',
  channel_type: 'Channel::TwilioSms',
  medium: 'whatsapp',
  phone_number: '+5511900000005',
  callback_webhook_url: 'https://app.exemplo.com.br/twilio/callback',
};
const estado = {};
const montar = async (componente, stubs = {}, acoes = {}) => {
  const wrapper = mount(componente, {
    global: global(criarLoja(estado, acoes), { Avatar: true, ...stubs }),
  });
  await flushPromises();
  return wrapper;
};

beforeEach(() => {
  estado.flag = true;
  estado.flagOficial = true;
  estado.papel = 'administrator';
  estado.caixas = [{ ...DA_META }, { ...DA_TWILIO }];
  replace.mockClear();
  prepararSdk.mockReset();
  rodar.mockReset();
  prepararSdk.mockResolvedValue();
  InboxMembersAPI.show.mockReset();
  InboxMembersAPI.show.mockResolvedValue({ data: { payload: [EU] } });
});

describe('Quem atende no WhatsApp oficial', () => {
  it('pelo Facebook ou pela Meta, diz que o WhatsApp oficial conectou', async () => {
    rota.params.inbox_id = '50';
    const wrapper = await montar(QuemAtende);
    expect(wrapper.find('[data-conexao="CONECTOU"]').text()).toContain(
      'WhatsApp oficial conectado'
    );
    expect(wrapper.text()).toContain('WhatsApp oficial');
    expect(wrapper.text()).not.toContain('QR Code');
  });

  it('na Twilio, diz que os dados conferem e que falta um passo lá', async () => {
    rota.params.inbox_id = '51';
    const wrapper = await montar(QuemAtende);
    expect(wrapper.find('[data-conexao="CONFERIU"]').text()).toContain(
      'Os dados da Twilio conferem'
    );
  });

  it('com a flag do oficial desligada, leva às configurações do canal', async () => {
    rota.params.inbox_id = '50';
    estado.flagOficial = false;
    await montar(QuemAtende);
    expect(replace).toHaveBeenCalledWith({
      name: 'settings_inbox_show',
      params: { accountId: 7, inboxId: 50 },
    });
  });
});

describe('Pronto no WhatsApp oficial', () => {
  beforeEach(() => {
    rota.name = 'settings_inboxes_pronto';
  });

  it('sugere a mensagem pronta no lugar de trazer conversas antigas', async () => {
    rota.params.inbox_id = '50';
    const wrapper = await montar(CanalPronto);
    expect(wrapper.find('h1').text()).toBe(
      'Pronto. Seu WhatsApp já atende por aqui'
    );
    const proximos = wrapper
      .findAll('[data-proximo]')
      .map(item => item.attributes('data-proximo'));
    expect(proximos).toEqual(['TESTE', 'MODELO', 'AJUSTAR']);
  });

  it('quem não administra a conta não recebe o atalho da mensagem pronta', async () => {
    rota.params.inbox_id = '50';
    estado.papel = 'agent';
    const wrapper = await montar(CanalPronto);
    expect(
      wrapper.findAll('[data-proximo]').map(i => i.attributes('data-proximo'))
    ).toEqual(['TESTE', 'AJUSTAR']);
  });

  it('o número veio do WhatsApp Business: as conversas estão chegando e o lembrete dos 14 dias', async () => {
    rota.params.inbox_id = '50';
    estado.caixas[0].provider_config = { signup_is_coexistence: true };
    const wrapper = await montar(CanalPronto);
    expect(wrapper.find('[data-do-aplicativo]').text()).toContain(
      'a cada 14 dias'
    );
  });

  it('o Facebook ainda pede o cadastro do número: conclui ali mesmo, entrando com o Facebook', async () => {
    rota.params.inbox_id = '50';
    estado.caixas[0].reauthorization_required = true;
    estado.caixas[0].provider_config = { source: 'embedded_signup' };
    rodar.mockResolvedValue({ code: 'c', waba_id: 'w' });
    reautorizar.mockResolvedValue({ data: { success: true } });
    const wrapper = await montar(CanalPronto);
    expect(wrapper.find('h1').text()).toBe(
      'Quase lá. Falta concluir o cadastro do número'
    );
    expect(wrapper.find('[data-ler-agora]').exists()).toBe(false);
    await wrapper.find('[data-concluir-cadastro]').trigger('click');
    await flushPromises();
    expect(reautorizar).toHaveBeenCalledWith({
      inboxId: 50,
      code: 'c',
      waba_id: 'w',
    });
  });

  it('o cadastro não foi concluído: diz o que fazer e oferece o suporte', async () => {
    rota.params.inbox_id = '50';
    estado.caixas[0].reauthorization_required = true;
    estado.caixas[0].provider_config = { source: 'embedded_signup' };
    rodar.mockResolvedValue({ code: 'c', waba_id: 'w' });
    reautorizar.mockRejectedValue({
      response: { data: { error: 'Número não confere' } },
    });
    const wrapper = await montar(CanalPronto);
    await wrapper.find('[data-concluir-cadastro]').trigger('click');
    await flushPromises();
    const aviso = wrapper.find('[data-falta-o-cadastro]');
    expect(aviso.attributes('data-cadastro')).toBe('falhou');
    expect(aviso.text()).toContain('O cadastro do número não foi concluído');
    await wrapper.find('[data-ver-resposta]').trigger('click');
    expect(wrapper.find('[data-resposta]').text()).toBe('Número não confere');
  });

  it('conectado com os dados da Meta e parado: o suporte é a saída', async () => {
    rota.params.inbox_id = '50';
    estado.caixas[0].reauthorization_required = true;
    estado.caixas[0].provider_config = { source: 'manual_setup_v2' };
    const wrapper = await montar(CanalPronto);
    expect(wrapper.find('[data-concluir-cadastro]').exists()).toBe(false);
    expect(wrapper.find('[data-falta-o-cadastro]').text()).toContain(
      'O suporte confere com você'
    );
    // O título e o subtítulo não mandam concluir um cadastro que a tela não oferece.
    expect(wrapper.find('h1').text()).toBe(
      'Quase lá. Falta a Meta liberar o número'
    );
    expect(wrapper.text()).toContain('A Meta ainda precisa liberar o número');
    expect(wrapper.text()).not.toContain('O Facebook ainda pede');
  });

  it('a janela do Facebook não carregou: diz o que fazer, sem culpar o Facebook, e oferece o suporte', async () => {
    rota.params.inbox_id = '50';
    estado.caixas[0].reauthorization_required = true;
    estado.caixas[0].provider_config = { source: 'embedded_signup' };
    prepararSdk.mockRejectedValue(new Error('script'));
    const wrapper = await montar(CanalPronto, {
      PedirAjudaAEquipe: { template: '<button data-pedir-ajuda />' },
    });
    await wrapper.find('[data-concluir-cadastro]').trigger('click');
    await flushPromises();
    expect(rodar).not.toHaveBeenCalled();
    const aviso = wrapper.find('[data-falta-o-cadastro]');
    expect(aviso.attributes('data-cadastro')).toBe('sem-facebook');
    expect(aviso.text()).toContain('A janela do Facebook não carregou');
    expect(wrapper.find('[data-pedir-ajuda]').exists()).toBe(true);
  });

  it('o cadastro concluiu mas a lista não veio: oferece atualizar, sem pedir o Facebook de novo', async () => {
    rota.params.inbox_id = '50';
    estado.caixas[0].reauthorization_required = true;
    estado.caixas[0].provider_config = { source: 'embedded_signup' };
    rodar.mockResolvedValue({ code: 'c', waba_id: 'w' });
    reautorizar.mockResolvedValue({ data: { success: true } });
    const buscar = vi.fn(() => false);
    const wrapper = await montar(CanalPronto, {}, { 'inboxes/get': buscar });
    buscar.mockClear();
    await wrapper.find('[data-concluir-cadastro]').trigger('click');
    await flushPromises();
    expect(
      wrapper.find('[data-falta-o-cadastro]').attributes('data-cadastro')
    ).toBe('lista');
    expect(wrapper.find('[data-concluir-cadastro]').exists()).toBe(false);
    buscar.mockReturnValue(true);
    await wrapper.find('[data-atualizar-a-tela]').trigger('click');
    await flushPromises();
    expect(rodar).toHaveBeenCalledTimes(1);
    expect(buscar).toHaveBeenCalledTimes(2);
    expect(
      wrapper.find('[data-falta-o-cadastro]').attributes('data-cadastro')
    ).toBe('parado');
  });

  it('a janela do Facebook sumiu no cadastro: depois de um tempo, abre de novo', async () => {
    vi.useFakeTimers();
    rota.params.inbox_id = '50';
    estado.caixas[0].reauthorization_required = true;
    estado.caixas[0].provider_config = { source: 'embedded_signup' };
    rodar.mockReturnValue(new Promise(() => {}));
    reabrir.mockReset();
    const wrapper = await montar(CanalPronto);
    await wrapper.find('[data-concluir-cadastro]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-nao-ve-a-janela]').exists()).toBe(false);
    await vi.advanceTimersByTimeAsync(20 * 1000);
    await wrapper.find('[data-abrir-de-novo]').trigger('click');
    expect(reabrir).toHaveBeenCalledTimes(1);
    vi.useRealTimers();
  });

  it('na Twilio, falta colar o endereço; o teste pede a mensagem chegando', async () => {
    rota.params.inbox_id = '51';
    const wrapper = await montar(CanalPronto);
    expect(wrapper.find('h1').text()).toBe(
      'Falta um passo para receber mensagens'
    );
    expect(wrapper.find('[data-endereco-da-twilio]').text()).toContain(
      'https://app.exemplo.com.br/twilio/callback'
    );
    expect(wrapper.find('[data-passo="falta"]').exists()).toBe(true);
    await wrapper.find('[data-fazer-teste]').trigger('click');
    expect(wrapper.find('h1').text()).toBe('Vamos ver se as mensagens chegam');
    expect(wrapper.find('[data-teste]').text()).toContain('mande um "oi"');
    expect(wrapper.find('[data-teste]').text()).toContain('0005');
    await wrapper.find('[data-nao-chegou]').trigger('click');
    expect(wrapper.find('[data-falta-um-passo]').exists()).toBe(true);
    // Um aviso só: o do endereço vira alerta, com o endereço a conferir logo abaixo.
    const aviso = wrapper.find('[data-nao-chegou-aviso]');
    expect(aviso.text()).toContain('A mensagem não chegou');
    expect(aviso.find('[data-endereco-da-twilio]').exists()).toBe(true);
    expect(wrapper.text()).not.toContain(
      'Cole este endereço no painel da Twilio'
    );
  });
});

describe('WhatsappOficialPorta', () => {
  const tela = async () =>
    (await montar(WhatsappOficialPorta))
      .find('[data-tela]')
      .attributes('data-tela');

  beforeEach(() => {
    rota.name = 'settings_inboxes_page_channel';
    rota.params = { accountId: '7', sub_page: 'whatsapp' };
    rota.query = {};
    conta.metaFora = false;
    window.chatwootConfig = { whatsappAppId: '123' };
  });

  it('com a flag desligada, as telas de sempre', async () => {
    estado.flagOficial = false;
    expect(await tela()).toBe('antiga');
  });

  it('sem provedor, o Facebook; com provedor, o outro jeito escolhido', async () => {
    expect(await tela()).toBe('facebook');
    rota.query = { provider: 'whatsapp_manual' };
    expect(await tela()).toBe('meta');
    rota.query = { provider: 'twilio' };
    expect(await tela()).toBe('twilio');
    rota.query = { provider: '360dialog' };
    expect(await tela()).toBe('antiga');
  });

  it('sem o aplicativo do Facebook na instalação, o principal são os dados da Meta', async () => {
    window.chatwootConfig = { whatsappAppId: 'none' };
    expect(await tela()).toBe('meta');
  });
});
