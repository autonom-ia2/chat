import { flushPromises, mount } from '@vue/test-utils';
import QRCode from 'qrcode';
import MessageAPI from 'dashboard/api/inbox/message';
import PrimeirosPassosAPI from 'dashboard/api/primeirosPassos';
import onboarding from 'dashboard/i18n/locale/pt_BR/onboardingTrail.json';
import PrimeiraResposta from '../PrimeiraResposta.vue';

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
  I18nT: { props: ['keypath'], template: '<span>{{ keypath }}</span>' },
}));
vi.mock('qrcode', () => ({ default: { toDataURL: vi.fn() } }));
vi.mock('dashboard/api/inbox/message', () => ({ default: { retry: vi.fn() } }));
vi.mock('dashboard/api/primeirosPassos', () => ({
  default: { teste: vi.fn(), chave: vi.fn() },
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountId: { value: 7 } }),
}));

const LINK = 'https://wa.me/5541999880142?text=Oi';
const ESPERANDO = {
  situacao: 'esperando',
  link: LINK,
  texto: 'Oi, Pneus Sul!',
  outras: [],
};
const RESPONDENDO = {
  situacao: 'respondendo',
  nome: 'Marcos',
  falas: [{ texto: 'Oi, Pneus Sul!', do_agente: false }],
};
const RESPONDEU = {
  ...RESPONDENDO,
  situacao: 'respondeu',
  segundos: 9,
  chave_propria: true,
  falas: [
    ...RESPONDENDO.falas,
    { texto: 'Oi! Aqui é a Duda.', do_agente: true },
  ],
};
const OUTRA = {
  id: 5,
  nome: 'Marcos',
  telefone: '+5541988887777',
  comeco: 'Bom dia',
};

describe('PrimeiraResposta', () => {
  let wrapper;
  const servidor = PrimeirosPassosAPI.teste;

  const abrir = async (props = {}) => {
    wrapper = mount(PrimeiraResposta, {
      props: {
        canal: { id: 42, name: '+5541999880142', channel_type: 'Channel::Api' },
        agente: 'Duda',
        empresa: 'Pneus Sul',
        ...props,
      },
      global: {
        stubs: {
          Button: false,
          PedirAoSuporte: {
            props: ['rotulo', 'motivo'],
            template: '<button :data-motivo="motivo">{{ rotulo }}</button>',
          },
        },
      },
    });
    await flushPromises();
  };
  const passar = async ms => {
    await vi.advanceTimersByTimeAsync(ms);
    await flushPromises();
  };
  const tocar = async rotulo => {
    await wrapper
      .findAll('button')
      .find(botao => botao.text().includes(rotulo))
      .trigger('click');
    await flushPromises();
  };
  const falou = () => wrapper.emitted('fala').at(-1)[0];

  beforeEach(() => {
    vi.useFakeTimers();
    localStorage.clear();
    servidor.mockReset().mockResolvedValue(ESPERANDO);
    QRCode.toDataURL.mockResolvedValue('data:image/png;base64,AA');
  });
  afterEach(() => {
    wrapper.unmount();
    vi.useRealTimers();
  });

  describe('o "oi" que não chega', () => {
    const DA_TWILIO = {
      id: 51,
      name: 'Vendas',
      channel_type: 'Channel::TwilioSms',
      medium: 'whatsapp',
    };

    it('na Twilio, leva ao endereço que ela precisa conferir lá', async () => {
      await abrir({ canal: DA_TWILIO, voltou: true });
      expect(wrapper.find('[data-nao-chegou]').exists()).toBe(false);
      await passar(60 * 1000);
      await tocar('Não chegou? Conferir o endereço');
      expect(wrapper.emitted('naoChegou')).toHaveLength(1);

      await tocar('Só tenho o celular da empresa');
      expect(wrapper.find('[data-nao-chegou]').exists()).toBe(true);
    });

    it('o "oi" do Guia não saiu: a saída aparece na hora', async () => {
      servidor.mockResolvedValue({
        ...ESPERANDO,
        guia_manda: true,
        mandou: false,
      });
      await abrir({ canal: DA_TWILIO, voltou: true });
      await tocar('Só tenho o celular da empresa');
      expect(wrapper.find('[data-nao-chegou]').exists()).toBe(true);
    });

    it('outra mensagem chegou: o endereço está certo, e a pergunta é outra', async () => {
      servidor.mockResolvedValue({ ...ESPERANDO, outras: [OUTRA] });
      await abrir({ canal: DA_TWILIO, voltou: true });
      await passar(60 * 1000);
      expect(wrapper.find('[data-nao-chegou]').exists()).toBe(false);
      expect(wrapper.text()).toContain('Chegou outra mensagem');
    });

    it('nos outros WhatsApps não há endereço para conferir', async () => {
      await abrir({ voltou: true });
      await passar(60 * 1000);
      expect(wrapper.find('[data-qr]').exists()).toBe(true);
      expect(wrapper.find('[data-nao-chegou]').exists()).toBe(false);
    });
  });

  it('mostra que conectou, depois o código do oi, e segue sozinha até ligar', async () => {
    await abrir();
    expect(servidor).toHaveBeenCalledWith(42, 'post');
    expect(wrapper.text()).toContain('WhatsApp conectado');
    expect(wrapper.find('button').exists()).toBe(false);

    await passar(2500);
    expect(wrapper.find('[data-qr] img').exists()).toBe(true);
    expect(QRCode.toDataURL.mock.calls[0][0]).toBe(LINK);

    servidor.mockResolvedValue(RESPONDENDO);
    await passar(3000);
    expect(wrapper.text()).toContain('Você');
    expect(falou()).toBe('Chegou! Duda está respondendo.');

    servidor.mockResolvedValue(RESPONDEU);
    await passar(3000);
    expect(wrapper.text()).toContain('Oi! Aqui é a Duda.');

    // A resposta veio em duas mensagens.
    servidor.mockResolvedValue({
      ...RESPONDEU,
      falas: [
        ...RESPONDEU.falas,
        { texto: 'Do que precisa?', do_agente: true },
      ],
    });
    await passar(3000);
    expect(wrapper.text()).toContain('Do que precisa?');

    servidor.mockResolvedValue({ situacao: 'ligado', motivo: null });
    await tocar('Ligar Duda para todos');
    expect(servidor).toHaveBeenLastCalledWith(42, 'post', 'ligar');
    expect(wrapper.text()).toContain('Pneus Sul está atendendo');
  });

  it('sem teste para fazer, oferece as conversas', async () => {
    servidor.mockResolvedValue({ situacao: 'sem_teste' });
    await abrir();
    expect(wrapper.find('button').exists()).toBe(true);

    servidor.mockRejectedValue(new Error('500'));
    wrapper.unmount();
    await abrir();
    await tocar(onboarding.ONBOARDING_TRAIL.COM_GUIA.CONECTAR.CONECTOU.BOTAO);
    expect(wrapper.emitted('verConversas')).toBeTruthy();
  });

  it('sem outro celular e sem o número do Guia, pede a alguém com o link', async () => {
    await abrir({ voltou: true });
    await tocar('Só tenho o celular da empresa');

    expect(wrapper.find('[data-mensagem]').text()).toBe('Oi, Pneus Sul!');
    expect(servidor).not.toHaveBeenCalledWith(42, 'post', 'mandar');
  });

  it('o navegador não deixa copiar: mostra o endereço', async () => {
    vi.stubGlobal('navigator', {
      clipboard: { writeText: () => Promise.reject(new Error('não')) },
    });
    await abrir({ voltou: true, noCelular: true });
    await tocar('Copiar o link');
    expect(wrapper.find('[data-mensagem]').text()).toBe(LINK);
    vi.unstubAllGlobals();
  });

  it('no celular da empresa, o Guia manda; se não chega, ela pede a alguém', async () => {
    servidor.mockImplementation(async (_, metodo, acao) => ({
      ...ESPERANDO,
      guia_manda: true,
      mandou: acao === 'mandar',
    }));
    await abrir({ voltou: true, noCelular: true });
    expect(servidor).toHaveBeenCalledWith(42, 'post', 'mandar');
    expect(wrapper.text()).toContain('está chegando');

    await passar(41000);
    expect(wrapper.find('[data-mensagem]').exists()).toBe(true);
    expect(falou()).toContain('não chegou');
  });

  it('mensagem com outro texto: ela diz que é o teste, e pode desfazer', async () => {
    servidor.mockResolvedValue({ ...ESPERANDO, outras: [OUTRA] });
    await abrir({ voltou: true });
    await tocar('Chegou outra mensagem');
    expect(wrapper.text()).toContain('Marcos');
    expect(wrapper.text()).toContain('Bom dia');

    servidor.mockResolvedValue({ ...RESPONDENDO, pelo_toque: true });
    await tocar('Marcos');
    expect(servidor).toHaveBeenCalledWith(42, 'patch', '', { conversa: 5 });

    servidor.mockResolvedValue(ESPERANDO);
    await tocar('Não era este');
    expect(servidor).toHaveBeenLastCalledWith(42, 'patch');
    expect(wrapper.find('[data-qr]').exists()).toBe(true);
  });

  it('a resposta demora: o Guia pede de novo sozinho, e só depois ela', async () => {
    const pedidos = () =>
      servidor.mock.calls.filter(([, , acao]) => acao === 'tentar').length;
    servidor.mockResolvedValue(RESPONDENDO);
    await abrir({ voltou: true });
    await passar(61000);
    expect(pedidos()).toBe(1);
    expect(wrapper.text()).toContain('chegou!');

    await passar(61000);
    expect(wrapper.text()).toContain('Duda ainda não respondeu');
    expect(wrapper.text()).not.toContain('Pedir ajuda ao suporte');
    await tocar('Pedir a resposta de novo');
    expect(pedidos()).toBe(2);
    expect(wrapper.text()).toContain('chegou!');

    // Continuou sem resposta: ela tem para onde ir.
    await passar(61000);
    expect(falou()).toContain('peça ajuda ao suporte');
    expect(wrapper.find('[data-motivo="NAO_RESPONDEU"]').exists()).toBe(true);
    await tocar('Ver minhas conversas');
    expect(wrapper.emitted('verConversas')).toHaveLength(1);
  });

  it('não ligou duas vezes: oferece o suporte e as conversas', async () => {
    servidor.mockResolvedValue({ ...RESPONDEU, motivo: 'x' });
    await abrir({ voltou: true });
    await tocar('Ligar Duda para todos');
    expect(falou()).toContain('Toque no botão de novo');
    expect(wrapper.text()).not.toContain('Pedir ajuda ao suporte');
    await tocar('Ligar Duda para todos');
    expect(falou()).toContain('Tente de novo ou peça ajuda');
    expect(wrapper.find('[data-motivo="NAO_LIGOU"]').exists()).toBe(true);
  });

  it('o WhatsApp não entregou: o Guia reenvia uma vez, e depois ela', async () => {
    MessageAPI.retry.mockResolvedValue({});
    servidor.mockResolvedValue({
      ...RESPONDENDO,
      conversa: 7,
      nao_sairam: [31, 32],
    });
    await abrir({ voltou: true });
    await passar(61000);
    expect(MessageAPI.retry.mock.calls).toEqual([
      [7, 31],
      [7, 32],
    ]);

    // Saiu e falhou de novo: agora ela vê o botão, sem reenvio sem fim.
    servidor.mockResolvedValue(RESPONDEU);
    await passar(4000);
    expect(wrapper.text()).toContain('Duda respondeu pelo WhatsApp.');
    servidor.mockResolvedValue({
      ...RESPONDENDO,
      conversa: 7,
      nao_sairam: [31],
    });
    await passar(66000);
    expect(wrapper.text()).toContain('Duda ainda não respondeu');
    expect(MessageAPI.retry).toHaveBeenCalledTimes(2);
  });

  it('não se sabe se a resposta saiu: só ela pede de novo', async () => {
    MessageAPI.retry.mockReset().mockResolvedValue({});
    servidor.mockResolvedValue({
      ...RESPONDENDO,
      conversa: 7,
      nao_sairam: [],
      na_duvida: [31],
    });
    await abrir({ voltou: true });
    await passar(65000);
    expect(MessageAPI.retry).not.toHaveBeenCalled();
    expect(servidor).not.toHaveBeenCalledWith(42, 'post', 'tentar', {
      sozinho: true,
    });
    expect(wrapper.text()).toContain('Duda ainda não respondeu');

    await tocar('Pedir a resposta de novo');
    expect(MessageAPI.retry.mock.calls).toEqual([[7, 31]]);
  });

  it('chegou só uma parte da resposta: o Guia reenvia cada mensagem uma vez', async () => {
    MessageAPI.retry.mockReset().mockResolvedValue({});
    const parte = { ...RESPONDEU, conversa: 7 };
    servidor.mockResolvedValue({ ...parte, nao_sairam: [32] });
    await abrir({ voltou: true });
    // A falha da outra só chega depois.
    servidor.mockResolvedValue({ ...parte, nao_sairam: [32, 33] });
    await passar(9000);

    expect(MessageAPI.retry.mock.calls).toEqual([
      [7, 32],
      [7, 33],
    ]);
    expect(wrapper.text()).toContain('9 segundos');
    expect(wrapper.text()).toContain('Ligar Duda para todos');
  });

  it('dá para ligar enquanto o Guia reenvia o resto', async () => {
    MessageAPI.retry.mockReset().mockReturnValue(new Promise(() => {}));
    servidor.mockResolvedValue({ ...RESPONDEU, conversa: 7, nao_sairam: [32] });
    await abrir({ voltou: true });

    servidor.mockResolvedValue({ situacao: 'ligado', motivo: null });
    await tocar('Ligar Duda para todos');
    expect(wrapper.text()).toContain('Pneus Sul está atendendo');
  });

  it('mandou um áudio: o balão diz o que é', async () => {
    servidor.mockResolvedValue({
      ...RESPONDENDO,
      falas: [{ texto: '', do_agente: false }],
    });
    await abrir({ voltou: true });
    expect(wrapper.text()).toContain('Arquivo ou áudio');
  });

  it('o prazo do Guia passou na conversa errada: ao desfazer, ela pede a alguém', async () => {
    servidor.mockResolvedValue({
      ...ESPERANDO,
      guia_manda: true,
      mandou: true,
      outras: [OUTRA],
    });
    await abrir({ voltou: true });
    await tocar('Só tenho o celular da empresa');
    servidor.mockResolvedValue({ ...RESPONDEU, pelo_toque: true });
    await passar(42000);
    servidor.mockResolvedValue({ ...ESPERANDO, guia_manda: true });
    await tocar('Não era este');
    expect(wrapper.text()).toContain('Peça para alguém mandar');
  });

  it('a rede falha ao começar: tenta de novo por dentro', async () => {
    servidor.mockRejectedValueOnce(new Error('rede'));
    await abrir({ voltou: true });
    expect(wrapper.find('[data-qr]').exists()).toBe(true);
  });

  it('falta a chave: ela cola ali mesmo, e o agente liga sozinho', async () => {
    servidor.mockResolvedValue({ ...RESPONDEU, chave_propria: false });
    await abrir({ voltou: true });
    expect(falou()).toContain('OpenAI');

    servidor.mockResolvedValue({ situacao: 'chave', motivo: 'falta_chave' });
    await tocar('Ligar Duda para todos');
    expect(wrapper.text()).toContain('Entre na sua conta da OpenAI');
    expect(wrapper.vm.tela).toBe('chave');

    servidor.mockResolvedValue({ situacao: 'ligado' });
    wrapper.findComponent({ name: 'ContaDaOpenAI' }).vm.$emit('pronta');
    await flushPromises();
    expect(wrapper.text()).toContain('Pneus Sul está atendendo');
  });

  it('colou a chave antes de ligar: confere e guarda, e quem liga é ela', async () => {
    const chave = `sk-${'a'.repeat(30)}`;
    servidor.mockResolvedValue({ ...RESPONDEU, chave_propria: false });
    PrimeirosPassosAPI.chave.mockResolvedValue('certa');
    await abrir({ voltou: true });
    servidor.mockResolvedValue(RESPONDEU);
    expect(wrapper.vm.colar(chave)).toBe(true);
    await flushPromises();
    expect(PrimeirosPassosAPI.chave).toHaveBeenCalledWith(chave);
    expect(servidor).not.toHaveBeenCalledWith(42, 'post', 'ligar');
    expect(wrapper.text()).toContain('Ligar Duda para todos');
    expect(falou()).toContain('Agora é só ligar');
  });

  it('chave colada antes da resposta não fica aqui', async () => {
    await abrir({ voltou: true });
    expect(wrapper.vm.colar(`sk-${'a'.repeat(30)}`)).toBe(false);
  });

  it('a nossa chave acabou no meio do teste: com a dela, o agente responde', async () => {
    servidor.mockResolvedValue({ situacao: 'chave', limite: true });
    await abrir({ voltou: true });
    expect(falou()).toContain('Guardei tudo o que fizemos');
    expect(wrapper.vm.tela).toBe('colar');

    servidor.mockResolvedValue(RESPONDENDO);
    wrapper.findComponent({ name: 'ContaDaOpenAI' }).vm.$emit('pronta');
    await flushPromises();
    expect(servidor).toHaveBeenLastCalledWith(42, 'post', 'tentar', undefined);
  });

  it('a conferência que estava no caminho não desfaz o toque', async () => {
    await abrir({ voltou: true });
    let responder;
    servidor.mockImplementationOnce(
      () =>
        new Promise(resolve => {
          responder = resolve;
        })
    );
    await passar(3000);
    servidor.mockResolvedValue(RESPONDENDO);
    document.dispatchEvent(new Event('visibilitychange'));
    await flushPromises();
    responder(ESPERANDO);
    await flushPromises();

    expect(wrapper.text()).toContain('chegou!');
  });
});
