import { mount, flushPromises } from '@vue/test-utils';
import QuemAtende from '../QuemAtende.vue';
import InboxMembersAPI from 'dashboard/api/inboxMembers';
import InboxesAPI from 'dashboard/api/inboxes';
import ConversationAPI from 'dashboard/api/inbox/conversation';
import { esquecerCanalSaindo, marcarCanalSaindo } from '../meta/canalSaindo';
import { CANAL, EU, criarLoja, destino, global } from './apoio';

// #3651 — Quem atende: caixas de marcar, quem cria já marcada, e a falha ao salvar fica na tela com as marcações.

vi.mock('vue-i18n', async () => {
  const { traduzir } = await import('./apoio');
  return {
    useI18n: () => ({ t: traduzir, locale: { value: 'pt_BR' } }),
    I18nT: { template: '<p><slot /></p>' },
  };
});

const { rota, push, replace, enderecoDe } = vi.hoisted(() => ({
  rota: {
    name: 'settings_inboxes_quem_atende',
    params: { accountId: '7', inbox_id: '42' },
    query: {},
  },
  push: vi.fn(),
  replace: vi.fn(),
  enderecoDe: ({ name }) => ({ href: `/endereco-de/${name}` }),
}));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push, replace, resolve: enderecoDe }),
}));
vi.mock('dashboard/api/inboxMembers', () => ({
  default: { show: vi.fn(), update: vi.fn() },
}));

vi.mock('dashboard/api/inboxes', () => ({ default: { delete: vi.fn() } }));
vi.mock('dashboard/api/inbox/conversation', () => ({
  default: { meta: vi.fn() },
}));

const DialogFalso = {
  data: () => ({ aberto: false }),
  methods: {
    open() {
      this.aberto = true;
    },
    close() {
      this.aberto = false;
    },
  },
  template: '<div v-if="aberto" data-dialog><slot /></div>',
};
const BRUNO = { id: 2, name: 'Bruno Lima', role: 'agent' };
const CARLA = { id: 3, name: 'Carla Dias', role: 'agent' };
const estado = { flag: true };
const buscarEquipe = vi.fn(() => true);

const montar = async (stubs = {}) => {
  const wrapper = mount(QuemAtende, {
    global: global(
      criarLoja(estado, {
        'agents/get': buscarEquipe,
        'inboxes/atualizarSinalDoSite': () => {},
      }),
      {
        Avatar: true,
        ...stubs,
      }
    ),
  });
  await flushPromises();
  return wrapper;
};
const caixa = (wrapper, id) =>
  wrapper.find(`[data-pessoa="${id}"] input[type="checkbox"]`);
const salvar = async wrapper => {
  await wrapper.find('form').trigger('submit');
  await flushPromises();
};

describe('QuemAtende', () => {
  beforeEach(() => {
    estado.flag = true;
    estado.caixas = [{ ...CANAL }];
    estado.equipe = [BRUNO, EU, CARLA];
    rota.query = {};
    replace.mockClear();
    buscarEquipe.mockReset();
    buscarEquipe.mockReturnValue(true);
    InboxMembersAPI.show.mockReset();
    InboxMembersAPI.show.mockResolvedValue({ data: { payload: [] } });
    InboxMembersAPI.update.mockReset();
    InboxMembersAPI.update.mockResolvedValue({});
  });

  it('quem está criando vem primeiro e marcada, e o canal conectado é dito no topo', async () => {
    const wrapper = await montar();
    expect(wrapper.find('h1').text()).toBe('Quem vai atender por este número?');
    expect(wrapper.find('[data-passo="agora"]').text()).toContain(
      'Quem atende'
    );
    expect(wrapper.find('[data-conexao="conectou"]').exists()).toBe(true);
    const nomes = wrapper.findAll('[data-pessoa]').map(linha => linha.text());
    expect(nomes[0]).toContain('Você (Ana Souza)');
    expect(nomes[0]).toContain('Se marcar, também recebe conversas');
    expect(caixa(wrapper, EU.id).element.checked).toBe(true);
    expect(caixa(wrapper, BRUNO.id).element.checked).toBe(false);
  });

  it('Instagram: fala do perfil, o aviso do Instagram no lugar do número e o passo 1 feito', async () => {
    estado.caixas = [
      {
        id: 42,
        name: 'lojaexemplo',
        channel_type: 'Channel::Instagram',
        provider_name: 'lojaexemplo',
      },
    ];
    const wrapper = await montar({
      ConectouNaMeta: {
        props: ['caixa'],
        template: '<p data-conectou-no-instagram>{{ caixa.provider_name }}</p>',
      },
    });
    expect(wrapper.find('h1').text()).toBe('Quem vai atender pelo Instagram?');
    expect(wrapper.text()).toContain('as conversas do @lojaexemplo');
    expect(wrapper.find('[data-conectou-no-instagram]').text()).toBe(
      'lojaexemplo'
    );
    expect(wrapper.find('[data-canal-da-jornada]').exists()).toBe(false);
    expect(wrapper.find('[data-passo="falta"]').exists()).toBe(false);
  });

  it('Facebook: fala da Página', async () => {
    estado.caixas = [
      { id: 42, name: 'Loja Exemplo', channel_type: 'Channel::FacebookPage' },
    ];
    const wrapper = await montar({ ConectouNaMeta: true });
    expect(wrapper.find('h1').text()).toBe('Quem vai atender pela Página?');
    expect(wrapper.text()).toContain('as conversas da Página Loja Exemplo');
    expect(wrapper.find('[data-canal-da-jornada]').exists()).toBe(false);
  });

  it('Instagram saindo: a espera toma o lugar da tela, sem deixar salvar, mesmo depois de o canal sumir da loja', async () => {
    const instagram = {
      id: 42,
      name: 'lojaexemplo',
      channel_type: 'Channel::Instagram',
      provider_name: 'lojaexemplo',
    };
    estado.caixas = [instagram];
    marcarCanalSaindo(instagram);
    const espera = {
      DesfazendoNaMeta: {
        props: ['saindo'],
        template: '<p data-espera>{{ saindo.caixa.provider_name }}</p>',
      },
    };
    const wrapper = await montar(espera);
    expect(wrapper.find('[data-espera]').text()).toBe('lojaexemplo');
    expect(wrapper.find('[data-quem-atende]').exists()).toBe(false);
    // O aviso do servidor tirou o canal da loja no meio da espera.
    estado.caixas = [];
    const depois = await montar(espera);
    expect(depois.find('[data-espera]').exists()).toBe(true);
    expect(depois.find('[data-canal-nao-achado]').exists()).toBe(false);
    esquecerCanalSaindo(42);
  });

  // A tela com o aviso e a janela de verdade: salvar e desfazer não podem correr juntos.
  describe('Instagram: salvar e desfazer ao mesmo tempo', () => {
    const INSTAGRAM = {
      id: 42,
      name: 'lojaexemplo',
      channel_type: 'Channel::Instagram',
      provider_name: 'lojaexemplo',
    };
    const naoEEste = wrapper => wrapper.find('[data-nao-e-este]');
    const salvarSemResposta = async () => {
      let responder;
      InboxMembersAPI.update.mockReturnValueOnce(
        new Promise((resolve, reject) => {
          responder = { salvou: resolve, falhou: reject };
        })
      );
      const wrapper = await montar({ Dialog: DialogFalso });
      await salvar(wrapper);
      return { wrapper, ...responder };
    };
    beforeEach(() => {
      estado.caixas = [INSTAGRAM];
      estado.flagMeta = true;
      InboxesAPI.delete.mockReset();
      ConversationAPI.meta.mockResolvedValue({
        data: { meta: { all_count: 0 } },
      });
    });
    afterEach(() => {
      estado.flagMeta = false;
      esquecerCanalSaindo(INSTAGRAM.id);
    });

    it.each(['a recontagem', 'o apagar'])(
      'salvar no ar: não dá para desfazer, e o Pronto não abre durante %s',
      async momento => {
        const { wrapper, salvou } = await salvarSemResposta();
        const semResposta = new Promise(() => {});
        if (momento === 'a recontagem')
          ConversationAPI.meta.mockReturnValue(semResposta);
        InboxesAPI.delete.mockReturnValue(semResposta);
        await naoEEste(wrapper).trigger('click');
        const desfazer = wrapper.find('[data-desfazer]');
        if (desfazer.exists()) await desfazer.trigger('click');
        await flushPromises();
        const desfazendo = wrapper
          .find('[data-trocar-perfil][data-passo="desfazendo"]')
          .exists();
        salvou({});
        await flushPromises();
        expect({ desfazendo, pronto: replace.mock.calls.length }).toEqual({
          desfazendo: false,
          pronto: 1,
        });
        expect(InboxesAPI.delete).not.toHaveBeenCalled();
      }
    );

    it('equipe carregando: o "Não é este perfil?" espera, porque a falha da carga fecharia a janela no meio do desfazer', async () => {
      let chegou;
      InboxMembersAPI.show.mockReturnValueOnce(
        new Promise(resolve => {
          chegou = resolve;
        })
      );
      const wrapper = await montar({ Dialog: DialogFalso });
      expect(naoEEste(wrapper).attributes('disabled')).toBeDefined();
      chegou({ data: { payload: [] } });
      await flushPromises();
      expect(naoEEste(wrapper).attributes('disabled')).toBeUndefined();
    });

    it('o canal desfeito em outra cópia da tela enquanto esta salvava: não segue para o Pronto', async () => {
      const { salvou } = await salvarSemResposta();
      marcarCanalSaindo(INSTAGRAM);
      salvou({});
      await flushPromises();
      expect(replace).not.toHaveBeenCalled();
    });

    // Duas cópias guardadas da mesma tela (keep-alive): a pessoa pede para desfazer numa, volta e avança, e cai na outra.
    describe('em duas cópias da tela', () => {
      const pedirParaDesfazer = async wrapper => {
        await naoEEste(wrapper).trigger('click');
        await wrapper.find('[data-desfazer]').trigger('click');
        await flushPromises();
      };
      const apagarSemResposta = () => {
        let responder;
        InboxesAPI.delete.mockReturnValueOnce(
          new Promise((resolve, reject) => {
            responder = { apagou: resolve, falhou: reject };
          })
        );
        return () => responder;
      };

      it('desfazendo numa: a outra não salva nem abre o Pronto, e as duas mostram a espera', async () => {
        const resposta = apagarSemResposta();
        const uma = await montar({ Dialog: DialogFalso });
        const outra = await montar({ Dialog: DialogFalso });
        await pedirParaDesfazer(uma);
        expect(InboxesAPI.delete).toHaveBeenCalledTimes(1);
        await salvar(outra);
        expect(InboxMembersAPI.update).not.toHaveBeenCalled();
        expect(replace).not.toHaveBeenCalled();
        resposta().apagou({});
        await flushPromises();
        expect(outra.find('[data-desfazendo-na-meta]').exists()).toBe(true);
        expect(uma.find('[data-desfazendo-na-meta]').exists()).toBe(true);
      });

      it('o desfazer falhou numa: a outra volta a salvar', async () => {
        const resposta = apagarSemResposta();
        const uma = await montar({ Dialog: DialogFalso });
        const outra = await montar({ Dialog: DialogFalso });
        await pedirParaDesfazer(uma);
        resposta().falhou(new Error('rede'));
        await flushPromises();
        await salvar(outra);
        expect(replace).toHaveBeenCalledTimes(1);
      });

      it('salvando numa: a outra não desfaz', async () => {
        const { salvou } = await salvarSemResposta();
        const outra = await montar({ Dialog: DialogFalso });
        expect(naoEEste(outra).attributes('disabled')).toBeDefined();
        salvou({});
        await flushPromises();
        expect(naoEEste(outra).attributes('disabled')).toBeUndefined();
      });
    });

    it('salvou e o Pronto ainda está carregando: o desfazer continua esperando', async () => {
      let abriu;
      replace.mockReturnValueOnce(
        new Promise(resolve => {
          abriu = resolve;
        })
      );
      const wrapper = await montar({ Dialog: DialogFalso });
      await salvar(wrapper);
      expect(replace).toHaveBeenCalledTimes(1);
      expect(naoEEste(wrapper).attributes('disabled')).toBeDefined();
      abriu();
      await flushPromises();
      expect(naoEEste(wrapper).attributes('disabled')).toBeUndefined();
    });

    it('salvar falhou: o "Não é este perfil?" volta a abrir', async () => {
      const { wrapper, falhou } = await salvarSemResposta();
      expect(naoEEste(wrapper).attributes('disabled')).toBeDefined();
      falhou(new Error('rede'));
      await flushPromises();
      await naoEEste(wrapper).trigger('click');
      expect(wrapper.find('[data-desfazer]').exists()).toBe(true);
    });
  });

  it('salva quem foi marcado e segue para o Pronto', async () => {
    const wrapper = await montar();
    await caixa(wrapper, BRUNO.id).setValue(true);
    await salvar(wrapper);
    expect(InboxMembersAPI.update).toHaveBeenCalledWith({
      inboxId: 42,
      agentList: [EU.id, BRUNO.id],
    });
    expect(replace).toHaveBeenCalledWith({
      name: 'settings_inboxes_pronto',
      params: { accountId: '7', inbox_id: '42' },
      query: {},
    });
  });

  // Salvar e abrir o Pronto são dois passos: o segundo falha quando a tela não carrega (internet, painel atualizado).
  describe.each([
    ['WhatsApp do celular', {}],
    [
      'WhatsApp oficial',
      { channel_type: 'Channel::Whatsapp', provider: 'whatsapp_cloud' },
    ],
    ['e-mail', { channel_type: 'Channel::Email', email: 'oi@exemplo.com' }],
    [
      'chat do site',
      {
        channel_type: 'Channel::WebWidget',
        website_url: 'https://exemplo.com',
      },
    ],
    [
      'Instagram',
      { channel_type: 'Channel::Instagram', provider_name: 'lojaexemplo' },
    ],
    ['Facebook', { channel_type: 'Channel::FacebookPage', page_id: '900' }],
  ])('%s: a equipe salvou e o Pronto não abriu', (_nome, dados) => {
    const abrirPagina = vi.fn();
    const FLAGS = [
      'flagOficial',
      'flagEmail',
      'flagSite',
      'flagMeta',
      'flagFacebook',
    ];
    beforeEach(() => {
      FLAGS.forEach(flag => {
        estado[flag] = true;
      });
      estado.caixas = [
        { ...CANAL, waha_provider: !dados.channel_type, ...dados },
      ];
      abrirPagina.mockReset();
      vi.stubGlobal('location', { assign: abrirPagina });
      replace.mockReset();
      replace.mockRejectedValueOnce(
        new TypeError('Failed to fetch dynamically imported module')
      );
    });

    afterEach(() => {
      window.dispatchEvent(new Event('pageshow'));
      FLAGS.forEach(flag => {
        estado[flag] = false;
      });
      vi.unstubAllGlobals();
      replace.mockReset();
    });

    it('não diz que não salvou, e tocar de novo só abre o Pronto', async () => {
      const wrapper = await montar();
      await salvar(wrapper);
      expect(wrapper.find('[data-nao-salvou]').exists()).toBe(false);
      expect(wrapper.find('[data-falta-so-abrir]').text()).toContain(
        'A equipe já está salva. Falta abrir a próxima tela.'
      );
      await salvar(wrapper);
      expect(InboxMembersAPI.update).toHaveBeenCalledTimes(1);
      expect(abrirPagina).toHaveBeenCalledWith(
        '/endereco-de/settings_inboxes_pronto'
      );
      const continuar = wrapper.find('[data-continuar]');
      expect(continuar.attributes('aria-busy')).toBe('true');
      expect(wrapper.find('[data-falta-so-abrir]').text()).toContain(
        'Abrindo a próxima tela'
      );
      await salvar(wrapper);
      expect(abrirPagina).toHaveBeenCalledTimes(1);
      window.dispatchEvent(new Event('pageshow'));
      await flushPromises();
      expect(continuar.attributes('aria-busy')).toBeUndefined();
    });

    it('sem internet, tocar de novo fica na tela; quando ela volta, abre o Pronto', async () => {
      const wrapper = await montar();
      await salvar(wrapper);
      window.dispatchEvent(new Event('offline'));
      await salvar(wrapper);
      expect(abrirPagina).not.toHaveBeenCalled();
      expect(wrapper.find('[data-falta-so-abrir]').text()).toContain(
        'Você está sem internet'
      );
      window.dispatchEvent(new Event('online'));
      await salvar(wrapper);
      expect(abrirPagina).toHaveBeenCalledTimes(1);
      expect(InboxMembersAPI.update).toHaveBeenCalledTimes(1);
    });

    it('mudou as marcações antes de tocar de novo: grava a lista nova', async () => {
      const wrapper = await montar();
      await salvar(wrapper);
      await caixa(wrapper, BRUNO.id).setValue(true);
      expect(wrapper.find('[data-falta-so-abrir]').exists()).toBe(false);
      await salvar(wrapper);
      expect(InboxMembersAPI.update).toHaveBeenCalledTimes(2);
      expect(InboxMembersAPI.update).toHaveBeenLastCalledWith({
        inboxId: 42,
        agentList: [EU.id, BRUNO.id],
      });
    });
  });

  it('Instagram: abrindo o Pronto, o desfazer espera; a página não saiu, e os dois voltam', async () => {
    estado.flagMeta = true;
    estado.caixas = [
      { id: 42, name: 'loja', channel_type: 'Channel::Instagram' },
    ];
    ConversationAPI.meta.mockResolvedValue({
      data: { meta: { all_count: 0 } },
    });
    vi.stubGlobal('location', { assign: vi.fn() });
    const wrapper = await montar({ Dialog: DialogFalso });
    replace.mockRejectedValueOnce(new TypeError('Failed to fetch'));
    await salvar(wrapper);
    const link = wrapper.find('[data-nao-e-este]');
    expect(link.attributes('disabled')).toBeUndefined();
    vi.useFakeTimers();
    await wrapper.find('form').trigger('submit');
    expect(link.attributes('disabled')).toBeDefined();
    vi.advanceTimersByTime(10 * 1000);
    vi.useRealTimers();
    await flushPromises();
    expect(link.attributes('disabled')).toBeUndefined();
    expect(
      wrapper.find('[data-continuar]').attributes('aria-busy')
    ).toBeUndefined();
    vi.unstubAllGlobals();
    estado.flagMeta = false;
  });

  it('o Pronto não abriu, a lista nova falhou e a pessoa voltou à de antes: grava, porque a resposta pode ter se perdido', async () => {
    const wrapper = await montar();
    replace.mockRejectedValueOnce(new TypeError('Failed to fetch'));
    await salvar(wrapper);
    await caixa(wrapper, BRUNO.id).setValue(true);
    InboxMembersAPI.update.mockRejectedValueOnce(new Error('Network Error'));
    await salvar(wrapper);
    expect(wrapper.find('[data-nao-salvou]').exists()).toBe(true);
    await caixa(wrapper, BRUNO.id).setValue(false);
    await salvar(wrapper);
    expect(InboxMembersAPI.update).toHaveBeenCalledTimes(3);
    expect(InboxMembersAPI.update).toHaveBeenLastCalledWith({
      inboxId: 42,
      agentList: [EU.id],
    });
  });

  it('abriu o Pronto e voltou: Continuar grava de novo, porque a equipe pode ter mudado', async () => {
    const wrapper = await montar();
    await salvar(wrapper);
    await salvar(wrapper);
    expect(InboxMembersAPI.update).toHaveBeenCalledTimes(2);
  });

  it('"Todas as pessoas" marca e desmarca a lista inteira', async () => {
    const wrapper = await montar();
    const todas = wrapper.find('[data-todas] input');
    await todas.setValue(true);
    expect(caixa(wrapper, CARLA.id).element.checked).toBe(true);
    await todas.setValue(false);
    expect(caixa(wrapper, EU.id).element.checked).toBe(false);
  });

  it('sem ninguém marcado, diz o que falta e não salva', async () => {
    const wrapper = await montar();
    await caixa(wrapper, EU.id).setValue(false);
    await salvar(wrapper);
    expect(wrapper.find('[data-ninguem]').text()).toContain(
      'Marque pelo menos uma pessoa'
    );
    expect(InboxMembersAPI.update).not.toHaveBeenCalled();
  });

  it('salvar falhou: o aviso fica na tela, as marcações continuam e o botão tenta de novo', async () => {
    InboxMembersAPI.update.mockRejectedValueOnce(new Error('rede'));
    const wrapper = await montar();
    await caixa(wrapper, BRUNO.id).setValue(true);
    await salvar(wrapper);
    const aviso = wrapper.find('[data-nao-salvou]');
    expect(aviso.text()).toContain('Não deu para salvar quem atende');
    expect(aviso.find('[data-pedir-ajuda]').exists()).toBe(true);
    expect(caixa(wrapper, BRUNO.id).element.checked).toBe(true);
    expect(replace).not.toHaveBeenCalled();
    await salvar(wrapper);
    expect(replace).toHaveBeenCalled();
  });

  it('salvar falhou e a pessoa desmarcou todo mundo: "Tentar de novo" diz que falta marcar alguém', async () => {
    InboxMembersAPI.update.mockRejectedValueOnce(new Error('rede'));
    const wrapper = await montar();
    await salvar(wrapper);
    await caixa(wrapper, EU.id).setValue(false);
    await salvar(wrapper);
    expect(wrapper.find('[data-ninguem]').text()).toContain(
      'Marque pelo menos uma pessoa'
    );
    expect(InboxMembersAPI.update).toHaveBeenCalledTimes(1);
  });

  it('sem ler o QR Code, a jornada não para: avisa que falta conectar e deixa escolher a equipe', async () => {
    estado.caixas = [{ ...CANAL, waha_nunca_conectada: true }];
    const wrapper = await montar();
    expect(wrapper.find('[data-conexao="falta"]').text()).toContain(
      'O WhatsApp ainda não está conectado'
    );
    // No celular, a pessoa continua vendo em que passo está; o que pulou vai embaixo (#3911).
    expect(wrapper.find('[data-passo-no-celular]').text()).toBe(
      'Passo 2 de 3 · Quem atende'
    );
    expect(wrapper.find('[data-falta-no-celular]').text()).toBe(
      'Ficou para depois: Conectar'
    );
    await salvar(wrapper);
    expect(replace).toHaveBeenCalled();
  });

  it('número bloqueado: o aviso diz o bloqueio pelo nome e não promete que ler o QR Code resolve', async () => {
    estado.caixas = [
      { ...CANAL, waha_desconectada: true, waha_motivo: 'banned' },
    ];
    const wrapper = await montar();
    const aviso = wrapper.find('[data-conexao="bloqueado"]');
    expect(aviso.text()).toContain('O WhatsApp bloqueou este número');
    expect(aviso.text()).not.toContain('QR Code');
    // O passo "Conectar" não ganha o ✓ enquanto o WhatsApp não conecta.
    expect(wrapper.findAll('[data-passo="feito"]')).toHaveLength(0);
    expect(wrapper.findAll('[data-passo="falta"]')).toHaveLength(1);
  });

  it('conexão em conserto do nosso lado: o aviso não promete que ler o QR Code resolve', async () => {
    estado.caixas = [
      { ...CANAL, waha_desconectada: true, waha_motivo: 'engine_issue' },
    ];
    const wrapper = await montar();
    const aviso = wrapper.find('[data-conexao="parada"]');
    expect(aviso.text()).toContain('mostramos o que falta para conectar');
    expect(aviso.text()).not.toContain('QR Code');
  });

  it('equipe de uma pessoa: não finge uma escolha', async () => {
    estado.equipe = [EU];
    const wrapper = await montar();
    expect(wrapper.find('h1').text()).toBe(
      'Por enquanto, você atende por este número'
    );
    expect(wrapper.find('[data-todas]').exists()).toBe(false);
    // #3837: sem caixinha travada; a pessoa aparece com o que ela já vê.
    expect(caixa(wrapper, EU.id).exists()).toBe(false);
    expect(wrapper.find('[data-so-eu]').text()).toContain('Você (Ana Souza)');
    expect(wrapper.find('[data-so-eu]').text()).toContain(
      'A única pessoa da equipe, por enquanto'
    );
    await salvar(wrapper);
    expect(InboxMembersAPI.update).toHaveBeenCalledWith({
      inboxId: 42,
      agentList: [EU.id],
    });
  });

  it('equipe sem o próprio usuário: não quebra e não mostra outra pessoa como você', async () => {
    estado.equipe = [];
    const vazia = await montar();
    expect(vazia.find('[data-so-eu]').exists()).toBe(false);
    estado.equipe = [BRUNO];
    const outra = await montar();
    expect(outra.find('[data-so-eu]').exists()).toBe(false);
    expect(caixa(outra, BRUNO.id).exists()).toBe(true);
  });

  it('com agente de IA, pergunta quem acompanha; quem já atendia pelo canal vem marcado', async () => {
    rota.query = { ia: '1' };
    InboxMembersAPI.show.mockResolvedValue({ data: { payload: [CARLA] } });
    const wrapper = await montar();
    expect(wrapper.find('h1').text()).toBe(
      'Quem da equipe acompanha as conversas?'
    );
    expect(caixa(wrapper, CARLA.id).element.checked).toBe(true);
    await salvar(wrapper);
    expect(replace.mock.calls[0][0].query).toEqual({ ia: '1' });
  });

  it('a equipe não carregou: diz isso e busca de novo', async () => {
    buscarEquipe.mockReturnValueOnce(false);
    const wrapper = await montar();
    expect(wrapper.find('[data-nao-buscou]').exists()).toBe(true);
    // Sem a lista, a jornada não para: dá para escolher depois, e o aviso de escolher a equipe agora sai.
    expect(destino(wrapper.find('[data-escolher-depois]')).name).toBe(
      'settings_inboxes_pronto'
    );
    expect(wrapper.find('[data-conexao]').exists()).toBe(false);
    await wrapper.find('[data-buscar-de-novo]').trigger('click');
    await flushPromises();
    expect(wrapper.findAll('[data-pessoa]')).toHaveLength(3);
  });
});
