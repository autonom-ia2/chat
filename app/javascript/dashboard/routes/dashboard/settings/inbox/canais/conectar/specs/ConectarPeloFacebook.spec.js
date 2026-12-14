import { reactive } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import ConectarPeloFacebook from '../ConectarPeloFacebook.vue';
import { criarLoja, global } from './apoio';

// #3651 PR 2 — Conectar o WhatsApp oficial pelo Facebook: o botão principal, o aviso do que muda no celular e cada
// caminho que não conecta, com a saída na tela.

vi.mock('vue-i18n', async () => {
  const { traduzir } = await import('./apoio');
  return { useI18n: () => ({ t: traduzir, locale: { value: 'pt_BR' } }) };
});

const { rota, replace, rodar, reabrir, prepararSdk } = vi.hoisted(() => ({
  rota: {
    name: 'settings_inboxes_page_channel',
    params: { accountId: '7', sub_page: 'whatsapp' },
    query: {},
  },
  replace: vi.fn(),
  rodar: vi.fn(),
  reabrir: vi.fn(),
  prepararSdk: vi.fn(),
}));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push: vi.fn(), replace }),
}));
vi.mock('dashboard/composables/useWhatsappEmbeddedSignup', () => ({
  SIGNUP_TIMEOUT_CODE: 'WHATSAPP_SIGNUP_TIMEOUT',
  useWhatsappEmbeddedSignup: () => ({
    runEmbeddedSignup: rodar,
    reopenEmbeddedSignup: reabrir,
  }),
}));
vi.mock('../../../channels/whatsapp/utils', () => ({
  setupFacebookSdk: prepararSdk,
}));

const CREDENCIAIS = { code: 'c', waba_id: 'w', is_coexistence: false };
const OFICIAL = {
  id: 50,
  name: 'Loja WhatsApp',
  channel_type: 'Channel::Whatsapp',
};
// Reativo: a lista de canais guardada na loja muda no meio do teste.
const estado = reactive({ caixas: [] });
const criar = vi.fn();
const buscarCanais = vi.fn(() => true);

const montar = async (props = {}) => {
  const wrapper = mount(ConectarPeloFacebook, {
    props,
    global: global(
      criarLoja(estado, {
        'inboxes/createWhatsAppEmbeddedSignup': criar,
        'inboxes/get': buscarCanais,
      }),
      { PedirAjudaAEquipe: { template: '<button data-pedir-ajuda />' } }
    ),
  });
  await flushPromises();
  return wrapper;
};
const conectar = async wrapper => {
  await wrapper.find('[data-continuar-com-o-facebook]').trigger('click');
  await flushPromises();
};
const estadoDaTela = wrapper =>
  wrapper.find('[data-conectar-oficial]').attributes('data-estado');

describe('ConectarPeloFacebook', () => {
  beforeEach(() => {
    estado.caixas = [];
    rodar.mockReset();
    criar.mockReset();
    replace.mockClear();
    buscarCanais.mockReset();
    buscarCanais.mockReturnValue(true);
    prepararSdk.mockReset();
    prepararSdk.mockResolvedValue();
  });

  it('mostra o botão do Facebook, o que acontece e onde o número está hoje', async () => {
    const wrapper = await montar();
    expect(wrapper.find('h1').text()).toBe('Conecte o WhatsApp da sua empresa');
    expect(wrapper.find('[data-continuar-com-o-facebook]').text()).toBe(
      'Continuar com o Facebook'
    );
    const casos = wrapper.findAll('[data-caso]').map(caso => caso.text());
    expect(casos[0]).toContain('No WhatsApp Business do celular?');
    expect(casos[1]).toContain('instale o WhatsApp Business');
    expect(casos[2]).toContain('código por SMS ou por ligação');
    // "Conectar de outro jeito" nasce fechado.
    expect(wrapper.find('[data-outra-forma]').exists()).toBe(false);
    await wrapper.find('[data-abrir-outro-jeito]').trigger('click');
    expect(
      wrapper.findAll('[data-outra-forma]').map(forma => forma.text())
    ).toEqual([
      expect.stringContaining('Já tenho os dados da Meta'),
      expect.stringContaining('Meu número é da Twilio'),
    ]);
  });

  it('cria o canal e segue para Quem atende', async () => {
    rodar.mockResolvedValue(CREDENCIAIS);
    criar.mockResolvedValue({ success: true, id: 50 });
    const wrapper = await montar();
    await conectar(wrapper);
    expect(criar).toHaveBeenCalledWith(expect.anything(), CREDENCIAIS);
    expect(buscarCanais).toHaveBeenCalled();
    expect(replace).toHaveBeenCalledWith({
      name: 'settings_inboxes_quem_atende',
      params: { accountId: '7', inbox_id: 50 },
      query: {},
    });
  });

  it('a janela fechou: o aviso fica, com o botão de abrir de novo', async () => {
    rodar.mockResolvedValue(null);
    const wrapper = await montar();
    await conectar(wrapper);
    expect(estadoDaTela(wrapper)).toBe('fechou');
    expect(wrapper.find('[data-fechou]').text()).toContain(
      'A janela do Facebook fechou antes do fim'
    );
    rodar.mockResolvedValue(CREDENCIAIS);
    criar.mockResolvedValue({ id: 50 });
    await wrapper.find('[data-abrir-de-novo]').trigger('click');
    await flushPromises();
    expect(replace).toHaveBeenCalled();
  });

  it('o Facebook recusou: frase de gente, e a resposta dele guardada', async () => {
    rodar.mockRejectedValue(new Error('User is not admin'));
    const wrapper = await montar();
    await conectar(wrapper);
    expect(estadoDaTela(wrapper)).toBe('falhou');
    expect(wrapper.text()).toContain('Não deu para conectar este número');
    expect(wrapper.find('[data-resposta]').exists()).toBe(false);
    await wrapper.find('[data-ver-resposta]').trigger('click');
    expect(wrapper.find('[data-resposta]').text()).toBe('User is not admin');
  });

  it('o número já está em um canal: diz qual e leva à lista', async () => {
    rodar.mockResolvedValue(CREDENCIAIS);
    criar.mockRejectedValue({
      response: {
        data: { code: 'phone_number_taken', phone_number: '+5511900000002' },
      },
    });
    const wrapper = await montar();
    await conectar(wrapper);
    expect(estadoDaTela(wrapper)).toBe('repetido');
    expect(wrapper.find('[data-repetido]').text()).toContain(
      'O número +55 11 90000-0002 já está conectado em um canal'
    );
    // Sem canal desta conta com o número, a saída principal é o suporte.
    expect(wrapper.find('[data-repetido] [data-pedir-ajuda]').exists()).toBe(
      true
    );
    expect(wrapper.text()).toContain('deve estar ligado em outra conta');
  });

  it('o número está no WhatsApp do celular desta conta: não é "este canal"', async () => {
    rodar.mockResolvedValue(CREDENCIAIS);
    criar.mockRejectedValue({
      response: {
        data: { code: 'phone_number_taken', phone_number: '+5511900000002' },
      },
    });
    const wrapper = await montar();
    estado.caixas = [
      {
        id: 51,
        name: 'Celular da loja',
        channel_type: 'Channel::Api',
        phone_number: '+5511900000002',
      },
    ];
    await conectar(wrapper);
    expect(wrapper.find('[data-abrir-o-canal]').exists()).toBe(false);
    expect(wrapper.find('[data-repetido] [data-pedir-ajuda]').exists()).toBe(
      true
    );
  });

  it('o número já está num canal desta conta: o botão abre esse canal', async () => {
    rodar.mockResolvedValue(CREDENCIAIS);
    criar.mockRejectedValue({
      response: {
        data: { code: 'phone_number_taken', phone_number: '+5511900000002' },
      },
    });
    const wrapper = await montar();
    estado.caixas = [{ ...OFICIAL, phone_number: '+5511900000002' }];
    await conectar(wrapper);
    const botao = wrapper.find('[data-abrir-o-canal]');
    expect(botao.text()).toContain('Abrir o canal Loja WhatsApp');
    expect(wrapper.find('[data-repetido]').text()).toContain(
      'Ele já está no canal Loja WhatsApp, nesta conta'
    );
    expect(wrapper.find('[data-repetido] [data-pedir-ajuda]').exists()).toBe(
      false
    );
  });

  it('a janela do Facebook sumiu: depois de um tempo, abre de novo na mesma tentativa', async () => {
    vi.useFakeTimers();
    let terminar;
    rodar.mockImplementationOnce(
      () =>
        new Promise(resolve => {
          terminar = resolve;
        })
    );
    reabrir.mockReset();
    const wrapper = await montar();
    await conectar(wrapper);
    expect(estadoDaTela(wrapper)).toBe('janela');
    expect(wrapper.find('[data-nao-ve-a-janela]').exists()).toBe(false);
    await vi.advanceTimersByTimeAsync(20 * 1000);
    await wrapper.find('[data-nao-ve-a-janela] button').trigger('click');
    await flushPromises();
    expect(reabrir).toHaveBeenCalledTimes(1);
    expect(rodar).toHaveBeenCalledTimes(1);
    expect(estadoDaTela(wrapper)).toBe('janela');
    expect(wrapper.find('[data-nao-ve-a-janela]').exists()).toBe(false);
    // A janela nova também pode se perder: a oferta volta.
    await vi.advanceTimersByTimeAsync(20 * 1000);
    expect(wrapper.find('[data-nao-ve-a-janela]').exists()).toBe(true);
    // Terminar em qualquer uma das janelas conecta.
    criar.mockResolvedValue({ id: 50 });
    terminar(CREDENCIAIS);
    await flushPromises();
    expect(replace).toHaveBeenCalled();
    vi.useRealTimers();
  });

  it('a conexão não terminou do nosso lado: não culpa o Facebook', async () => {
    rodar.mockResolvedValue(CREDENCIAIS);
    criar.mockRejectedValue({
      response: { data: { error: 'Token inválido' } },
    });
    const wrapper = await montar();
    await conectar(wrapper);
    expect(estadoDaTela(wrapper)).toBe('nao-terminou');
    expect(wrapper.text()).toContain(
      'O Facebook liberou, mas a conexão não terminou aqui'
    );
  });

  describe('o Facebook não confirmou', () => {
    beforeEach(() => vi.useFakeTimers());
    afterEach(() => vi.useRealTimers());

    const semConfirmar = () => {
      const erro = new Error('timeout');
      erro.code = 'WHATSAPP_SIGNUP_TIMEOUT';
      rodar.mockRejectedValue(erro);
    };

    it('confere a lista e segue sozinha quando o canal aparece', async () => {
      semConfirmar();
      const wrapper = await montar();
      await conectar(wrapper);
      expect(estadoDaTela(wrapper)).toBe('conferindo');
      estado.caixas = [OFICIAL];
      await vi.advanceTimersByTimeAsync(5000);
      await flushPromises();
      expect(replace).toHaveBeenCalledWith(
        expect.objectContaining({
          name: 'settings_inboxes_quem_atende',
          params: { accountId: '7', inbox_id: 50 },
        })
      );
    });

    it('criou, mas a lista não veio: confere até ela chegar e segue', async () => {
      rodar.mockResolvedValue(CREDENCIAIS);
      criar.mockResolvedValue({ id: 50, channel_type: 'whatsapp' });
      buscarCanais.mockReturnValue(false);
      const wrapper = await montar();
      await conectar(wrapper);
      expect(estadoDaTela(wrapper)).toBe('conferindo');
      expect(replace).not.toHaveBeenCalled();
      buscarCanais.mockReturnValue(true);
      estado.caixas = [OFICIAL];
      await vi.advanceTimersByTimeAsync(5000);
      await flushPromises();
      expect(replace).toHaveBeenCalledWith(
        expect.objectContaining({
          name: 'settings_inboxes_quem_atende',
          params: { accountId: '7', inbox_id: 50 },
        })
      );
    });

    it('quem saiu da tela durante a conferência não é levado de volta', async () => {
      semConfirmar();
      let soltar;
      const wrapper = await montar();
      buscarCanais.mockImplementationOnce(
        () =>
          new Promise(resolve => {
            soltar = resolve;
          })
      );
      await conectar(wrapper);
      wrapper.unmount();
      estado.caixas = [OFICIAL];
      soltar(true);
      await vi.advanceTimersByTimeAsync(61000);
      await flushPromises();
      expect(replace).not.toHaveBeenCalled();
    });

    it('sem a lista em dia antes do toque, não adivinha: diz e dá o caminho', async () => {
      semConfirmar();
      buscarCanais.mockReturnValueOnce(false);
      estado.caixas = [OFICIAL];
      const wrapper = await montar();
      await conectar(wrapper);
      expect(estadoDaTela(wrapper)).toBe('nao-confirmou');
      await vi.advanceTimersByTimeAsync(61000);
      expect(replace).not.toHaveBeenCalled();
    });

    it('depois de um minuto sem o canal, diz e dá o caminho', async () => {
      semConfirmar();
      const wrapper = await montar();
      await conectar(wrapper);
      await vi.advanceTimersByTimeAsync(61000);
      await flushPromises();
      expect(estadoDaTela(wrapper)).toBe('nao-confirmou');
      expect(wrapper.find('[data-tentar-de-novo]').exists()).toBe(true);
      expect(replace).not.toHaveBeenCalled();
    });
  });

  it('a janela do Facebook não carregou: diz e carrega de novo', async () => {
    prepararSdk.mockRejectedValueOnce(new Error('blocked'));
    const wrapper = await montar();
    expect(estadoDaTela(wrapper)).toBe('sem-facebook');
    expect(wrapper.find('[data-continuar-com-o-facebook]').exists()).toBe(
      false
    );
    await wrapper.find('[data-carregar-de-novo]').trigger('click');
    await flushPromises();
    expect(estadoDaTela(wrapper)).toBe('inicio');
  });

  it('com a Meta fora do ar, não mostra o botão do Facebook', async () => {
    const wrapper = await montar({ foraDoAr: true });
    expect(prepararSdk).not.toHaveBeenCalled();
    expect(wrapper.find('[data-continuar-com-o-facebook]').exists()).toBe(
      false
    );
    expect(wrapper.find('[data-fora-do-ar]').text()).toContain(
      'Por enquanto, não dá para entrar com o Facebook'
    );
    expect(wrapper.find('[data-usar-o-do-celular]').exists()).toBe(true);
  });
});
