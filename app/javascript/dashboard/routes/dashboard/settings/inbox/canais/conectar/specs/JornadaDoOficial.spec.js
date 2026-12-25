import { reactive } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import QuemAtende from '../QuemAtende.vue';
import CanalPronto from '../CanalPronto.vue';
import WhatsappOficialPorta from '../WhatsappOficialPorta.vue';
import InboxMembersAPI from 'dashboard/api/inboxMembers';
import { esquecerVoltaAoGuia, guardarVoltaAoGuia } from '../fimDaJornada';
import { EU, criarLoja, destino, global } from './apoio';

// #3651 PR 2 — Quem atende e Pronto com o WhatsApp oficial, e a porta que escolhe a jornada ou as telas de sempre.

vi.mock('vue-i18n', async () => {
  const { traduzir } = await import('./apoio');
  return { useI18n: () => ({ t: traduzir, locale: { value: 'pt_BR' } }) };
});

const {
  rota,
  replace,
  conta,
  rodar,
  reabrir,
  reautorizar,
  prepararSdk,
  lerEndereco,
  conferirEndereco,
} = vi.hoisted(() => ({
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
  lerEndereco: vi.fn(),
  conferirEndereco: vi.fn(),
}));
vi.mock('dashboard/composables/useWhatsappEmbeddedSignup', () => ({
  useWhatsappEmbeddedSignup: () => ({
    runEmbeddedSignup: rodar,
    reopenEmbeddedSignup: reabrir,
  }),
}));
vi.mock('dashboard/api/channel/whatsappChannel', () => ({
  default: {
    reauthorizeWhatsApp: reautorizar,
    getManualWebhookStatus: lerEndereco,
    setupManualWebhook: conferirEndereco,
  },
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
// Reativo: a lista que chega depois do cadastro muda o canal na tela.
const estado = reactive({});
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
  lerEndereco.mockReset();
  conferirEndereco.mockReset();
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
    const wrapper = await montar(CanalPronto, {
      PedirAjudaAEquipe: {
        props: { motivo: String, principal: Boolean },
        template:
          '<button data-pedir-ajuda :data-motivo="motivo" :data-principal="principal" />',
      },
    });
    expect(wrapper.find('[data-concluir-cadastro]').exists()).toBe(false);
    // O aviso diz o que o botão faz, sem repetir o título nem o nome do botão (#3832).
    expect(wrapper.find('[data-falta-o-cadastro]').text()).toContain(
      'O e-mail para o suporte abre pronto'
    );
    expect(wrapper.find('[data-falta-o-cadastro]').text()).not.toContain(
      'Toque em Pedir ajuda'
    );
    // O título e o subtítulo não mandam concluir um cadastro que a tela não oferece.
    expect(wrapper.find('h1').text()).toBe(
      'Quase lá. Falta a Meta liberar o número'
    );
    expect(wrapper.text()).toContain('Essa parte não depende de você');
    expect(wrapper.text()).not.toContain('O Facebook ainda pede');
    // O e-mail não fala em Facebook a quem nunca passou por ele.
    const ajuda = wrapper.find('[data-pedir-ajuda]');
    expect(ajuda.attributes('data-motivo')).toBe('META_LIBERAR');
    expect(ajuda.attributes('data-principal')).toBe('true');
    // Não é o canal dos dados da Meta conectado: a tela não pergunta pelo endereço.
    expect(lerEndereco).not.toHaveBeenCalled();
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

  it('o cadastro concluiu e a lista veio: vira o Pronto', async () => {
    rota.params.inbox_id = '50';
    estado.caixas[0].reauthorization_required = true;
    estado.caixas[0].provider_config = { source: 'embedded_signup' };
    rodar.mockResolvedValue({ code: 'c', waba_id: 'w' });
    reautorizar.mockResolvedValue({ data: { success: true } });
    const buscar = vi.fn(() => {
      estado.caixas[0].reauthorization_required = false;
      return true;
    });
    const wrapper = await montar(CanalPronto, {}, { 'inboxes/get': buscar });
    await wrapper.find('[data-concluir-cadastro]').trigger('click');
    await flushPromises();
    expect(wrapper.find('h1').text()).toBe(
      'Pronto. Seu WhatsApp já atende por aqui'
    );
    expect(wrapper.find('[data-falta-o-cadastro]').exists()).toBe(false);
  });

  it('o cadastro concluiu mas a lista não veio: tenta sozinha e depois oferece atualizar, sem pedir o Facebook', async () => {
    vi.useFakeTimers();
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
    // Enquanto tenta de novo, a tela diz que está concluindo.
    expect(
      wrapper.find('[data-falta-o-cadastro]').attributes('data-cadastro')
    ).toBe('concluindo');
    await vi.advanceTimersByTimeAsync(3 * 2000);
    await flushPromises();
    expect(buscar).toHaveBeenCalledTimes(4);
    const aviso = wrapper.find('[data-falta-o-cadastro]');
    expect(aviso.attributes('data-cadastro')).toBe('lista');
    // O título não contradiz o aviso: o cadastro está feito, falta a tela.
    expect(wrapper.find('h1').text()).toBe(
      'Quase lá. Só falta atualizar a tela'
    );
    expect(wrapper.text()).toContain('O cadastro do número foi concluído.');
    expect(aviso.text()).toContain('Esta tela não se atualizou sozinha');
    expect(wrapper.find('[data-concluir-cadastro]').exists()).toBe(false);
    // O cadastro está feito: o trilho não acusa a conexão.
    expect(
      wrapper.findAll('[data-trilho] li')[0].attributes('data-passo')
    ).toBe('feito');
    // Atualizar a tela não volta a dizer que falta concluir o cadastro: o título e o trilho ficam, e o botão carrega.
    buscar.mockClear();
    await wrapper.find('[data-atualizar-a-tela]').trigger('click');
    await flushPromises();
    expect(
      wrapper.find('[data-falta-o-cadastro]').attributes('data-cadastro')
    ).toBe('lista');
    expect(wrapper.find('[data-falta-o-cadastro]').text()).toContain(
      'Atualizando a tela'
    );
    expect(
      wrapper.find('[data-atualizar-a-tela]').attributes('aria-busy')
    ).toBe('true');
    expect(wrapper.find('h1').text()).toBe(
      'Quase lá. Só falta atualizar a tela'
    );
    expect(
      wrapper.findAll('[data-trilho] li')[0].attributes('data-passo')
    ).toBe('feito');
    // A lista não veio de novo: diz que tentou, e o suporte vira o principal.
    await vi.advanceTimersByTimeAsync(3 * 2000);
    await flushPromises();
    expect(buscar).toHaveBeenCalledTimes(4);
    expect(wrapper.find('[data-falta-o-cadastro]').text()).toContain(
      'Tentamos de novo e a tela não atualizou'
    );
    expect(wrapper.find('h1').text()).toBe(
      'Quase lá. Só falta atualizar a tela'
    );
    expect(wrapper.findAll('[data-pedir-ajuda-a-equipe]')).toHaveLength(1);
    // Atualizar a tela fica como o segundo botão.
    expect(wrapper.find('[data-atualizar-a-tela]').classes()).toContain(
      'ring-n-slate-7'
    );
    const html = wrapper.html();
    expect(html.indexOf('data-pedir-ajuda-a-equipe')).toBeGreaterThan(-1);
    expect(html.indexOf('data-pedir-ajuda-a-equipe')).toBeLessThan(
      html.indexOf('data-atualizar-a-tela')
    );
    buscar.mockImplementation(() => {
      estado.caixas[0].reauthorization_required = false;
      return true;
    });
    await wrapper.find('[data-atualizar-a-tela]').trigger('click');
    await flushPromises();
    expect(rodar).toHaveBeenCalledTimes(1);
    expect(wrapper.find('h1').text()).toBe(
      'Pronto. Seu WhatsApp já atende por aqui'
    );
    vi.useRealTimers();
  });

  it('o Facebook aceitou e o canal continua pedindo: entrar de novo não resolve, o suporte é a saída', async () => {
    rota.params.inbox_id = '50';
    estado.caixas[0].reauthorization_required = true;
    estado.caixas[0].provider_config = { source: 'embedded_signup' };
    rodar.mockResolvedValue({ code: 'c', waba_id: 'w' });
    reautorizar.mockResolvedValue({ data: { success: true } });
    const wrapper = await montar(CanalPronto, {
      PedirAjudaAEquipe: {
        props: { motivo: String, principal: Boolean },
        template:
          '<button data-pedir-ajuda :data-motivo="motivo" :data-principal="principal" />',
      },
    });
    await wrapper.find('[data-concluir-cadastro]').trigger('click');
    await flushPromises();
    const aviso = wrapper.find('[data-falta-o-cadastro]');
    expect(aviso.attributes('data-cadastro')).toBe('ainda-pede');
    expect(aviso.text()).toContain(
      'O Facebook aceitou, mas a Meta ainda não liberou o número'
    );
    expect(aviso.text()).toContain('Entrar de novo não resolve');
    expect(wrapper.find('h1').text()).toBe(
      'Quase lá. Falta a Meta liberar o número'
    );
    expect(wrapper.find('[data-concluir-cadastro]').exists()).toBe(false);
    const ajuda = wrapper.find('[data-pedir-ajuda]');
    expect(ajuda.attributes('data-motivo')).toBe('CADASTRO_NAO_FIRMOU');
    expect(ajuda.attributes('data-principal')).toBe('true');
  });

  describe('dados da Meta conectado: o Pronto confere o endereço das mensagens', () => {
    const ENDERECO =
      'https://app.exemplo.com.br/webhooks/whatsapp/+5511900000004';
    const ajuda = {
      PedirAjudaAEquipe: {
        props: { motivo: String, enderecoDasMensagens: String },
        template:
          '<button data-pedir-ajuda :data-motivo="motivo" :data-endereco="enderecoDasMensagens" />',
      },
    };
    beforeEach(() => {
      rota.params.inbox_id = '50';
      estado.caixas[0].provider_config = { source: 'manual_setup_v2' };
    });

    it('a Meta não confirmou: não diz que já atende, e oferece conferir de novo e o suporte', async () => {
      lerEndereco.mockResolvedValue({
        data: {
          callback_configured: false,
          subscription_verified: true,
          callback_url: ENDERECO,
        },
      });
      const wrapper = await montar(CanalPronto, ajuda);
      expect(lerEndereco).toHaveBeenCalledWith(50);
      expect(wrapper.find('h1').text()).toBe(
        'Quase lá. Falta a Meta confirmar o endereço das mensagens'
      );
      expect(wrapper.text()).toContain('O canal está criado e já envia');
      expect(
        wrapper.find('[data-canal-pronto]').attributes('data-conectado')
      ).toBe('false');
      expect(wrapper.find('[data-nao-chegam]').text()).toContain(
        'as mensagens dos clientes não chegam aqui'
      );
      expect(wrapper.find('[data-proximos]').exists()).toBe(false);
      expect(wrapper.find('[data-ver-conversas]').exists()).toBe(false);
      const pedir = wrapper.find('[data-pedir-ajuda]');
      expect(pedir.attributes('data-motivo')).toBe('META_ENDERECO');
      expect(pedir.attributes('data-endereco')).toBe(ENDERECO);

      conferirEndereco.mockResolvedValue({
        data: {
          callback_configured: true,
          subscription_verified: true,
          callback_url: ENDERECO,
        },
      });
      await wrapper.find('[data-conferir-de-novo]').trigger('click');
      await flushPromises();
      expect(conferirEndereco).toHaveBeenCalledWith(50);
      expect(wrapper.find('h1').text()).toBe(
        'Pronto. Seu WhatsApp já atende por aqui'
      );
      expect(wrapper.find('[data-proximos]').exists()).toBe(true);
    });

    it('conferir de novo falhou: continua no aviso, com a resposta da Meta guardada', async () => {
      lerEndereco.mockResolvedValue({
        data: { callback_configured: false, subscription_verified: false },
      });
      conferirEndereco.mockRejectedValue({
        response: { data: { message: '(#2200) Callback verification failed' } },
      });
      const wrapper = await montar(CanalPronto, ajuda);
      await wrapper.find('[data-conferir-de-novo]').trigger('click');
      await flushPromises();
      expect(wrapper.find('[data-nao-chegam]').text()).toContain(
        'Conferimos agora e a Meta ainda não confirmou'
      );
      // Depois de conferir sem resolver, o suporte vem primeiro, uma vez só.
      expect(wrapper.findAll('[data-pedir-ajuda]')).toHaveLength(1);
      const html = wrapper.html();
      expect(html.indexOf('data-pedir-ajuda')).toBeLessThan(
        html.indexOf('data-conferir-de-novo')
      );
      await wrapper.find('[data-ver-resposta-da-meta]').trigger('click');
      expect(wrapper.find('[data-resposta-da-meta]').text()).toBe(
        '(#2200) Callback verification failed'
      );
    });

    it('a conferência de novo não chegou ao servidor: não diz que conferiu, e conferir segue como principal', async () => {
      lerEndereco.mockResolvedValue({
        data: { callback_configured: false, subscription_verified: false },
      });
      conferirEndereco.mockRejectedValue(new Error('Network Error'));
      const wrapper = await montar(CanalPronto, ajuda);
      await wrapper.find('[data-conferir-de-novo]').trigger('click');
      await flushPromises();
      expect(wrapper.find('[data-nao-chegam]').text()).not.toContain(
        'Conferimos agora'
      );
      // O erro da internet não aparece como resposta da Meta.
      expect(wrapper.find('[data-ver-resposta-da-meta]').exists()).toBe(false);
      expect(wrapper.findAll('[data-pedir-ajuda]')).toHaveLength(1);
      const html = wrapper.html();
      expect(html.indexOf('data-conferir-de-novo')).toBeLessThan(
        html.indexOf('data-pedir-ajuda')
      );
    });

    it('a Meta confirmou, ou a conferência não respondeu: vale o canal, e é o Pronto', async () => {
      lerEndereco.mockResolvedValue({
        data: { callback_configured: true, subscription_verified: true },
      });
      let wrapper = await montar(CanalPronto, ajuda);
      expect(wrapper.find('h1').text()).toBe(
        'Pronto. Seu WhatsApp já atende por aqui'
      );
      lerEndereco.mockRejectedValue(new Error('rede'));
      wrapper = await montar(CanalPronto, ajuda);
      expect(wrapper.find('h1').text()).toBe(
        'Pronto. Seu WhatsApp já atende por aqui'
      );
      expect(wrapper.find('[data-nao-chegam]').exists()).toBe(false);
    });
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
    // O suporte vem primeiro, e o teste de novo diz que é de novo.
    const html = wrapper.html();
    expect(html.indexOf('data-pedir-ajuda')).toBeLessThan(
      html.indexOf('data-fazer-teste')
    );
    expect(wrapper.find('[data-fazer-teste]').text()).toContain(
      'Já conferi. Testar de novo'
    );
  });

  describe('quem veio dos Primeiros passos com o Guia (#4087)', () => {
    beforeEach(() => guardarVoltaAoGuia(7));
    afterEach(() => {
      esquecerVoltaAoGuia();
      rota.query = {};
    });

    it('na Twilio, colou e volta direto ao Guia, que é quem faz o teste', async () => {
      rota.params.inbox_id = '51';
      const wrapper = await montar(CanalPronto);
      const botao = wrapper.find('[data-fazer-teste]');
      expect(botao.text()).toContain('COM_GUIA.CONECTAR.JA_COLEI');
      expect(destino(botao).name).toBe('first_steps');
      await botao.trigger('click');
      expect(wrapper.find('[data-teste]').exists()).toBe(false);
    });

    it('o "oi" não chegou ao Guia: abre no endereço a conferir, e testar de novo volta a ele', async () => {
      rota.params.inbox_id = '51';
      rota.query = { nao_chegou: '1' };
      const wrapper = await montar(CanalPronto);
      expect(wrapper.find('[data-nao-chegou-aviso]').text()).toContain(
        'https://app.exemplo.com.br/twilio/callback'
      );
      expect(wrapper.find('[data-resumo]').text()).toContain('Vendas Twilio');
      const botao = wrapper.find('[data-fazer-teste]');
      expect(botao.text()).toContain('Já conferi. Testar de novo');
      expect(destino(botao).name).toBe('first_steps');
      // O teste com o Guia é o principal; o suporte vem depois.
      const html = wrapper.html();
      expect(html.indexOf('data-fazer-teste')).toBeLessThan(
        html.indexOf('data-pedir-ajuda')
      );
    });

    it('na Meta, o Pronto tem um caminho só: o Guia', async () => {
      rota.params.inbox_id = '50';
      const wrapper = await montar(CanalPronto);
      expect(destino(wrapper.find('[data-ver-conversas]')).name).toBe(
        'first_steps'
      );
      expect(wrapper.find('[data-outro-canal]').exists()).toBe(false);
      expect(wrapper.find('[data-proximos]').exists()).toBe(false);
    });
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
