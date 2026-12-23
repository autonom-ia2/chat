import { flushPromises, mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import ptBR from 'dashboard/i18n/locale/pt_BR/metaAdsComentariosIa.json';
import en from 'dashboard/i18n/locale/en/metaAdsComentariosIa.json';
import CuidarDono from '../CuidarDono.vue';
import {
  ANA,
  BIA,
  ENTREGA_DIRETA,
  painelDoCuidado,
  rede,
} from './painelDoCuidado';

// #2212 e #3306: o dono escolhe onde a IA responde e quem responde, escreve a mensagem do privado (só com o privado) e vê
// como fica, com a Prévia do servidor. "Ligar" devolve a mensagem, o "para quem", a frase, `escrita` e `quem`.
const push = vi.fn();
const replace = vi.fn();
const rota = { path: '/cuidar', params: {}, query: {} };
vi.mock('vue-router', () => ({
  useRouter: () => ({
    push,
    replace: (...args) => replace(...args),
    resolve: ({ path, query }) => ({
      fullPath: `${path}?${new URLSearchParams(query)}`,
    }),
  }),
  useRoute: () => rota,
}));
// #4009: a chave de pessoa próxima da conta.
const proxima = vi.hoisted(() => ({ value: false }));
vi.mock('dashboard/components-next/contato-relacao/useProximaLigada', () => ({
  useProximaLigada: () => proxima,
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
// As chaves de permissão que faltam a quem abre a tela.
const chaves = vi.hoisted(() => ({ faltam: [] }));
vi.mock('dashboard/composables/useCanManage', () => ({
  usePermissionGranted: chave => ({ value: !chaves.faltam.includes(chave) }),
}));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin: { value: true } }),
}));
vi.mock(
  'dashboard/routes/dashboard/autonomia/agentes/composables/usePermissoesDaJornada',
  () => ({
    usePermissoesDaJornada: () => ({ podeConectarCanal: { value: true } }),
  })
);

// Um cuidado que só chama no privado: modo → mensagem → como fica.
const painel = (extra = {}) =>
  painelDoCuidado({
    modes: ['private'],
    phrases: ['Te mandei no privado!', 'Olha o privado!'],
    ...extra,
  });
const quem = (extra = {}) => ({
  modes: ['private'],
  agent_id: null,
  ...extra,
});
const semEscrita = { assuntoProibido: '', tom: '' };

const montadas = [];
const i18nPtBR = () =>
  createI18n({ legacy: false, locale: 'pt_BR', messages: { pt_BR: ptBR } });
const montar = ({ data = painel(), preview, i18n, ...props } = {}) => {
  const wrapper = mount(CuidarDono, {
    props: {
      data,
      preview: preview || vi.fn().mockResolvedValue(null),
      ...props,
    },
    global: {
      plugins: [i18n || i18nPtBR()],
    },
  });
  montadas.push(wrapper);
  return wrapper;
};
const proximo = wrapper => wrapper.find('[data-ia-dono-next]');
const passo = wrapper =>
  wrapper.find('[data-ia-dono]').attributes('data-ia-dono-step');

const naMensagem = async props => {
  const wrapper = montar(props);
  await proximo(wrapper).trigger('click');
  return wrapper;
};
const noFim = async props => {
  const wrapper = montar(props);
  while (proximo(wrapper).exists()) {
    // eslint-disable-next-line no-await-in-loop
    await proximo(wrapper).trigger('click');
  }
  await flushPromises();
  return wrapper;
};
const modo = (wrapper, valor) => wrapper.find(`[data-ia-modo="${valor}"]`);

describe('CuidarDono (#2212)', () => {
  beforeEach(() => {
    push.mockClear();
    replace.mockClear();
    chaves.faltam = [];
    rota.params = {};
    rota.query = {};
    sessionStorage.clear();
  });
  afterEach(() => {
    montadas.splice(0).forEach(wrapper => wrapper.unmount());
  });

  describe('passo 1: onde a IA responde (#3306)', () => {
    it('o cuidado novo começa com os dois, e só no comentário são 2 passos, sem a mensagem', async () => {
      const wrapper = montar({ data: painelDoCuidado() });
      expect(modo(wrapper, 'comment').attributes('aria-checked')).toBe('true');
      expect(modo(wrapper, 'private').attributes('aria-checked')).toBe('true');
      expect(wrapper.text()).toContain('Passo 1 de 3');

      await modo(wrapper, 'private').trigger('click');
      expect(wrapper.text()).toContain('Passo 1 de 2');
      await proximo(wrapper).trigger('click');
      await flushPromises();

      expect(wrapper.find('[data-ia-dono-message]').exists()).toBe(false);
      expect(wrapper.find('[data-ia-dono-start]').exists()).toBe(true);
    });

    it('sem nenhum marcado, não continua', async () => {
      const wrapper = montar();
      await modo(wrapper, 'private').trigger('click');

      expect(wrapper.find('[data-ia-modo-nada]').exists()).toBe(true);
      expect(proximo(wrapper).element.disabled).toBe(true);
    });

    it('a Página sem a permissão da Meta: só no comentário, e a opção do privado diz o que falta', async () => {
      const draft = vi.fn();
      const wrapper = montar({
        draft,
        data: painelDoCuidado({
          network: 'facebook',
          private_available: false,
          modes: ['private'],
        }),
      });

      expect(modo(wrapper, 'private').element.disabled).toBe(true);
      expect(modo(wrapper, 'private').text()).toContain(
        'A Meta ainda não liberou o Messenger'
      );
      expect(modo(wrapper, 'comment').attributes('aria-checked')).toBe('true');
      expect(proximo(wrapper).element.disabled).toBe(false);
      expect(draft).not.toHaveBeenCalled();
    });

    it('sem agente: o privado segue com a mensagem do dono; com o comentário, não continua', async () => {
      const sem = rede({ agente: null, direct: null, motivo: 'sem_porta' });
      const wrapper = montar({
        data: painelDoCuidado({ responders: [sem], agents: [] }),
      });
      expect(proximo(wrapper).element.disabled).toBe(true);

      await modo(wrapper, 'comment').trigger('click');
      expect(proximo(wrapper).element.disabled).toBe(false);
    });

    it('criar o agente leva o que já foi marcado, para continuar de onde parou', async () => {
      const sem = rede({ agente: null, direct: null, motivo: 'sem_porta' });
      rota.params = { postId: '1790' };
      rota.query = { perfil: 'instagram-7' };
      const wrapper = montar({
        data: painelDoCuidado({ responders: [sem], agents: [] }),
      });
      await wrapper.find('[data-acao="criar"]').trigger('click');

      expect(push).toHaveBeenCalledWith({
        name: 'autonomia_agents_builder',
        params: {},
        query: {
          comentarios: '1790',
          perfil: 'instagram-7',
          volta: '/cuidar?perfil=instagram-7&modos=comment%2Cprivate',
        },
      });
    });

    it('na volta da criação, começa no passo seguinte, com o novo agente escolhido', async () => {
      rota.query = {
        agente: '7',
        novo: '1',
        modos: 'comment,private',
        perfil: 'instagram-7',
      };
      const wrapper = montar({ data: painelDoCuidado({ message: 'Oi!' }) });

      // O endereço vale uma vez: da próxima, vale o que foi gravado.
      expect(replace).toHaveBeenCalledWith({
        query: { perfil: 'instagram-7' },
      });
      expect(passo(wrapper)).toBe('2');
      expect(wrapper.find('[data-ia-dono-criado]').text()).toContain('Bia');
      expect(wrapper.text()).toContain('quem continua é Ana');
      await proximo(wrapper).trigger('click');
      await wrapper.find('[data-ia-dono-start]').trigger('click');
      expect(wrapper.emitted('done')[0][0].quem).toEqual({
        modes: ['comment', 'private'],
        agent_id: BIA.id,
      });
    });
  });

  describe('com um agente que já existe, vindo de Agentes (#3306)', () => {
    it('começa no passo 1, com ele escolhido, sem dizer que foi criado', async () => {
      rota.query = { agente: '7', modos: 'comment', perfil: 'instagram-7' };
      const wrapper = montar({ data: painelDoCuidado() });

      expect(replace).toHaveBeenCalledWith({
        query: { perfil: 'instagram-7' },
      });
      expect(passo(wrapper)).toBe('1');
      expect(wrapper.find('[data-ia-quem]').text()).toContain('Bia');
      expect(wrapper.text()).not.toContain('Agente criado');
      await proximo(wrapper).trigger('click');
      await wrapper.find('[data-ia-dono-start]').trigger('click');
      expect(wrapper.emitted('done')[0][0].quem).toEqual({
        modes: ['comment'],
        agent_id: BIA.id,
      });
    });

    it('no post com privado, não pula o passo que mostra quem responde', () => {
      rota.query = { agente: '7' };
      const wrapper = montar({
        data: painelDoCuidado({
          modes: ['comment', 'private'],
          message: 'Oi!',
        }),
      });

      expect(passo(wrapper)).toBe('1');
      expect(wrapper.find('[data-ia-dono-criado]').exists()).toBe(false);
    });

    it('parado: não é escolhido, e a tela diz sem chamar de criado', () => {
      rota.query = { agente: '99' };
      const wrapper = montar({ data: painelDoCuidado() });

      expect(wrapper.find('[data-ia-dono-trazido-parado]').text()).toContain(
        'Seu agente de comentários está parado'
      );
    });
  });

  describe('o que não pode acontecer no passo 1 (#3306)', () => {
    const quemBotoes = wrapper =>
      wrapper
        .findAll('[data-ia-quem-botao]')
        .map(botao => botao.attributes('data-acao'));
    const semAgente = rede({
      agente: null,
      direct: null,
      motivo: 'sem_porta',
    });
    const desligados = rede({
      agente: null,
      direct: null,
      motivo: 'agentes_desligados',
    });

    it('o agente criado que ainda não responde não é escolhido, e a tela diz', async () => {
      rota.query = { agente: '99', novo: '1', modos: 'comment,private' };
      const wrapper = montar({ data: painelDoCuidado({ message: 'Oi!' }) });

      expect(passo(wrapper)).toBe('1');
      expect(wrapper.find('[data-ia-dono-trazido-parado]').text()).toContain(
        'O agente que você criou'
      );
      await proximo(wrapper).trigger('click');
      await proximo(wrapper).trigger('click');
      await wrapper.find('[data-ia-dono-start]').trigger('click');
      expect(wrapper.emitted('done')[0][0].quem.agent_id).toBeNull();
    });

    it('com os agentes desligados, "só no privado" aparece onde a Meta o libera', () => {
      const data = { responders: [desligados], agents: [] };
      expect(quemBotoes(montar({ data: painelDoCuidado(data) }))).toEqual([
        'so-privado',
      ]);

      const travado = montar({
        data: painelDoCuidado({ ...data, private_available: false }),
      });
      expect(quemBotoes(travado)).toEqual([]);
      expect(travado.find('[data-ia-quem]').text()).not.toContain(
        'Ainda posso chamar no privado'
      );
    });

    it('sem agente e sem poder criar um: diz a quem pedir e deixa seguir no privado', async () => {
      chaves.faltam = ['autonomia_manage', 'autonomia_view'];
      const wrapper = montar({
        data: painelDoCuidado({ responders: [semAgente], agents: [] }),
      });

      expect(wrapper.find('[data-ia-quem-pedir]').text()).toBe(
        'Peça a quem cuida da conta.'
      );
      expect(quemBotoes(wrapper)).toEqual(['so-privado']);
      await wrapper.find('[data-acao="so-privado"]').trigger('click');
      expect(wrapper.find('[data-ia-dono-message]').exists()).toBe(true);
    });

    it('o agente parado, para quem não abre Agentes: diz a quem pedir, sem o caminho', () => {
      chaves.faltam = ['autonomia_manage', 'autonomia_view'];
      const wrapper = montar({
        data: painelDoCuidado({
          responders: [rede({ motivo: 'porta_parada' })],
        }),
      });

      expect(wrapper.find('[data-ia-quem]').text()).toContain(
        'Peça a quem cuida da conta.'
      );
      expect(quemBotoes(wrapper)).toEqual(['trocar']);
    });
  });

  describe('só no comentário (#3306)', () => {
    const soComentario = (extra = {}) =>
      painelDoCuidado({ modes: ['comment'], ...extra });

    it('mostra a pergunta do post com a resposta, e liga sem mexer no que é do privado', async () => {
      const preview = vi.fn().mockResolvedValue({
        recebe: null,
        nao: null,
        dono: null,
        publico: {
          id: '1',
          author: 'carla',
          text: 'Cobre bagagem?',
          network: 'instagram',
          answer: 'Cobre sim, até 23 kg.',
        },
      });
      const wrapper = await noFim({
        preview,
        data: soComentario({
          message: 'A antiga',
          para_quem: 'Quem pedir',
          temas: ['link'],
        }),
      });

      expect(preview).toHaveBeenCalledWith(
        'Quem pedir',
        semEscrita,
        { modes: ['comment'], agent_id: null },
        undefined
      );
      expect(wrapper.find('[data-ia-no-comentario]').text()).toContain(
        '@carla'
      );
      expect(wrapper.find('[data-ia-no-comentario-resposta]').text()).toBe(
        'Cobre sim, até 23 kg.'
      );
      expect(wrapper.find('[data-ia-dono-example="recebe"]').exists()).toBe(
        false
      );
      expect(wrapper.find('[data-ia-dono-rules]').exists()).toBe(false);

      await wrapper.find('[data-ia-dono-start]').trigger('click');
      expect(wrapper.emitted('done')[0][0]).toMatchObject({
        message: 'A antiga',
        paraQuem: 'Quem pedir',
        phrase: '',
        escrita: { temas: ['link'] },
        quem: { modes: ['comment'], agent_id: null },
      });
    });

    it('a prévia que falha avisa que é um exemplo e deixa ligar', async () => {
      const wrapper = await noFim({ data: soComentario() });

      expect(wrapper.find('[data-ia-dono-examples-failed]').exists()).toBe(
        true
      );
      expect(wrapper.find('[data-ia-no-comentario]').text()).toContain(
        'Exemplo de comentário'
      );
      expect(wrapper.find('[data-ia-dono-start]').element.disabled).toBe(false);
    });

    it.each([
      [false, []],
      [
        true,
        [
          'Pessoa próxima: conversa pessoal fica com você.',
          'Quem já é cliente: respondo, mas não como se fosse a primeira compra.',
        ],
      ],
    ])(
      'com a chave de pessoa próxima %s, o que não responde diz quem fala (#4009)',
      async (ligada, frases) => {
        proxima.value = ligada;
        const wrapper = await noFim({ data: soComentario() });
        proxima.value = false;
        const linhas = wrapper
          .findAll('[data-ia-nao-respondo] li')
          .map(linha => linha.text());

        expect(linhas).toHaveLength(5 + frases.length);
        expect(linhas.slice(1, 1 + frases.length)).toEqual(frases);
      }
    );

    it('diz o que não responde, e o assunto do dono refaz a prévia', async () => {
      const preview = vi.fn().mockResolvedValue(null);
      const wrapper = await noFim({ preview, data: soComentario() });
      const bloco = wrapper.find('[data-ia-nao-respondo]');
      expect(bloco.text()).toContain('Reclamação:');
      expect(bloco.text()).toContain('Preço, telefone e dado pessoal:');

      await wrapper.find('[data-ia-assunto-abrir]').trigger('click');
      await wrapper.find('[data-ia-assunto-campo]').setValue('reembolso');
      await wrapper.find('[data-ia-assunto-pronto]').trigger('click');
      await flushPromises();

      expect(wrapper.find('[data-ia-assunto]').text()).toContain('reembolso');
      expect(preview).toHaveBeenLastCalledWith(
        expect.any(String),
        { assuntoProibido: 'reembolso', tom: '' },
        { modes: ['comment'], agent_id: null },
        undefined
      );
    });
  });

  it('o agente escolhido e guardado vai na prévia e em "Ligar"', async () => {
    const preview = vi.fn().mockResolvedValue(null);
    const wrapper = await noFim({
      preview,
      data: painel({
        message: 'Oi!',
        responders: [rede({ escolhido: true, agente: BIA })],
        agents: [ANA, BIA],
      }),
    });

    expect(preview.mock.lastCall[2]).toEqual(
      quem({ agent_id: BIA.id, ...ENTREGA_DIRETA })
    );
    await wrapper.find('[data-ia-dono-start]').trigger('click');
    expect(wrapper.emitted('done')[0][0].quem).toEqual(
      quem({ agent_id: BIA.id })
    );
  });

  it('a mensagem: sem ela não continua; com ela, vai ao último passo', async () => {
    const wrapper = await naMensagem();
    expect(passo(wrapper)).toBe('2');
    expect(proximo(wrapper).element.disabled).toBe(true);

    await wrapper
      .find('[data-ia-dono-message]')
      .setValue('Oi! O link: loja.com');
    expect(proximo(wrapper).element.disabled).toBe(false);
    await proximo(wrapper).trigger('click');

    expect(passo(wrapper)).toBe('3');
  });

  describe('a mensagem: o que eu vi na foto (#2454)', () => {
    it('com a leitura da foto (flag ligada): o bloco aparece junto da mensagem e pede a leitura', async () => {
      const photo = vi.fn().mockResolvedValue({
        status: 'ready',
        text: 'Um bolo de cenoura',
        corrected: false,
      });
      const wrapper = await naMensagem({ photo, fixPhoto: vi.fn() });
      await flushPromises();

      expect(wrapper.find('[data-ia-foto]').text()).toContain(
        'Um bolo de cenoura'
      );
      expect(photo).toHaveBeenCalledTimes(1);
    });

    it('sem ela (flag desligada): nada da foto, nada pedido', () => {
      const wrapper = montar();

      expect(wrapper.find('[data-ia-foto]').exists()).toBe(false);
    });
  });

  describe('a mensagem com o começo escrito pela IA (mockup aprovado)', () => {
    const pendente = () => {
      let resolver;
      const promessa = new Promise(resolve => {
        resolver = resolve;
      });
      return [promessa, valor => resolver(valor)];
    };

    it('o cuidado novo abre com o começo da IA e o texto "Escrevi um começo"', async () => {
      const draft = vi.fn().mockResolvedValue('Oi! O e-book sai por R$ 29.');
      const wrapper = await naMensagem({ draft });
      await flushPromises();

      expect(draft).toHaveBeenCalledTimes(1);
      expect(wrapper.find('[data-ia-dono-message]').element.value).toBe(
        'Oi! O e-book sai por R$ 29.'
      );
      expect(wrapper.find('[data-ia-dono-what-text]').text()).toContain(
        'Escrevi um começo com base no post'
      );
      expect(proximo(wrapper).element.disabled).toBe(false);
    });

    it('enquanto a IA escreve, avisa; sem começo, o campo fica vazio com o texto de sempre', async () => {
      const [promessa, resolver] = pendente();
      const wrapper = await naMensagem({ draft: () => promessa });
      await flushPromises();
      expect(wrapper.find('[data-ia-dono-writing]').exists()).toBe(true);

      resolver('');
      await flushPromises();

      expect(wrapper.find('[data-ia-dono-writing]').exists()).toBe(false);
      expect(wrapper.find('[data-ia-dono-message]').element.value).toBe('');
      expect(wrapper.find('[data-ia-dono-what-text]').text()).toContain(
        'Escreva a mensagem que a pessoa recebe'
      );
    });

    it('o que o dono digitou enquanto a IA escrevia não é trocado', async () => {
      const [promessa, resolver] = pendente();
      const wrapper = await naMensagem({ draft: () => promessa });
      await wrapper.find('[data-ia-dono-message]').setValue('A minha');

      resolver('Oi! Da IA.');
      await flushPromises();

      expect(wrapper.find('[data-ia-dono-message]').element.value).toBe(
        'A minha'
      );
    });

    it('a IA sem resposta em 15 s: o campo fica vazio, com o texto de sempre', async () => {
      vi.useFakeTimers();
      try {
        const wrapper = await naMensagem({
          draft: () => new Promise(() => {}),
        });
        await vi.advanceTimersByTimeAsync(15000);

        expect(wrapper.find('[data-ia-dono-writing]').exists()).toBe(false);
        expect(wrapper.find('[data-ia-dono-message]').element.value).toBe('');
      } finally {
        vi.useRealTimers();
      }
    });

    it('cuidado já escrito ou mudando: não pede começo à IA', async () => {
      const draft = vi.fn().mockResolvedValue('Oi! Da IA.');
      montar({ draft, data: painel({ message: 'A do dono' }) });
      montar({ draft, changing: true });
      await flushPromises();

      expect(draft).not.toHaveBeenCalled();
    });
  });

  it('a mensagem não explica a frase automática: o dono só a escreve (pedido do Rodrigo no teste real)', async () => {
    const wrapper = await naMensagem();
    expect(wrapper.text()).not.toContain('No fim');
    expect(wrapper.text()).not.toContain('mensagem automática');
  });

  it('o limite da mensagem é em bytes, como a Meta conta', async () => {
    const wrapper = await naMensagem();
    // 501 letras com acento: 1002 bytes, com menos de 1000 letras.
    await wrapper.find('[data-ia-dono-message]').setValue('é'.repeat(501));

    expect(wrapper.find('[data-ia-dono-too-long]').exists()).toBe(true);
    expect(proximo(wrapper).element.disabled).toBe(true);

    await wrapper.find('[data-ia-dono-message]').setValue('é'.repeat(500));
    expect(wrapper.find('[data-ia-dono-too-long]').exists()).toBe(false);
    expect(proximo(wrapper).element.disabled).toBe(false);
  });

  it('como fica: pede a prévia e mostra quem recebe; quem não recebe não precisa de cartão', async () => {
    const preview = vi.fn().mockResolvedValue({
      recebe: { author: 'carla', text: 'Qual o preço?', network: 'instagram' },
      nao: { author: 'joao', text: 'Lindo!', network: 'instagram' },
    });
    const wrapper = montar({
      data: painel({ message: 'Oi!', para_quem: 'Quem perguntar o preço' }),
      preview,
    });
    await proximo(wrapper).trigger('click');
    await proximo(wrapper).trigger('click');
    await flushPromises();

    expect(passo(wrapper)).toBe('3');
    expect(preview).toHaveBeenCalledWith(
      'Quem perguntar o preço',
      semEscrita,
      quem(ENTREGA_DIRETA),
      'Oi!'
    );
    expect(wrapper.find('[data-ia-dono-example="recebe"]').text()).toContain(
      '@carla'
    );
    // O balão é o privado inteiro: a mensagem do dono, sem nada no fim.
    expect(wrapper.find('[data-ia-dono-bubble]').text()).toBe('Oi!');
    expect(wrapper.find('[data-ia-dono-example="nao"]').exists()).toBe(false);
  });

  describe('como fica: a resposta dentro de um comentário (#2454)', () => {
    const abrirComResposta = async kind => {
      const preview = vi.fn().mockResolvedValue({
        recebe: {
          author: 'carla',
          text: 'Qual o preço?',
          network: 'instagram',
        },
        nao: null,
        resposta: {
          author: 'bia',
          text: 'Quanto custa o azul?',
          network: 'instagram',
          kind,
          parent: { author: 'joao', text: 'Lindo!', network: 'instagram' },
        },
      });
      const wrapper = montar({
        data: painel({ message: 'Oi!', para_quem: 'Quem perguntar o preço' }),
        preview,
      });
      await proximo(wrapper).trigger('click');
      await proximo(wrapper).trigger('click');
      await flushPromises();
      return wrapper.find('[data-ia-dono-example="resposta"]');
    };

    it('a resposta aparece dentro do comentário de cima, sem prometer o privado', async () => {
      const resposta = await abrirComResposta('recebe');

      expect(resposta.find('[data-ia-dono-reply-parent]').text()).toContain(
        '@joao'
      );
      expect(resposta.find('[data-ia-dono-reply]').text()).toContain(
        'Quanto custa o azul?'
      );
      expect(resposta.find('[data-ia-dono-reply-kind]').text()).toBe(
        'Tento mandar no privado; se a rede não deixar, respondo só aqui'
      );
    });

    it('a resposta em que não se aplica diz "Não se aplica"', async () => {
      const resposta = await abrirComResposta('nao');

      expect(resposta.find('[data-ia-dono-reply-kind]').text()).toBe(
        'Não se aplica'
      );
    });

    const abrirNoFio = async parentId => {
      const preview = vi.fn().mockResolvedValue({
        recebe: {
          id: 'c-1',
          author: 'ana',
          text: 'Quanto custa esse?',
          network: 'instagram',
        },
        nao: {
          id: 'c-2',
          author: 'carla',
          text: 'Lindo!',
          network: 'instagram',
        },
        resposta: {
          author: 'bia',
          text: 'Também quero saber!',
          network: 'instagram',
          kind: 'recebe',
          parent: {
            id: parentId,
            author: 'ana',
            text: 'Quanto custa esse?',
            network: 'instagram',
          },
        },
      });
      const wrapper = montar({
        data: painel({ message: 'Oi!', para_quem: 'Quem perguntar o preço' }),
        preview,
      });
      await proximo(wrapper).trigger('click');
      await proximo(wrapper).trigger('click');
      await flushPromises();
      return wrapper;
    };
    const vezes = (texto, trecho) => texto.split(trecho).length - 1;

    it('o de cima é um dos exemplos: a resposta fica dentro do cartão dele, e ele aparece uma vez só', async () => {
      const wrapper = await abrirNoFio('c-1');
      const cartao = wrapper.find('[data-ia-dono-example="recebe"]');

      expect(cartao.find('[data-ia-dono-reply]').text()).toContain(
        'Também quero saber!'
      );
      expect(cartao.find('[data-ia-dono-reply-kind]').text()).toBe(
        'Tento mandar no privado; se a rede não deixar, respondo só aqui'
      );
      expect(wrapper.find('[data-ia-dono-example="resposta"]').exists()).toBe(
        false
      );
      expect(wrapper.find('[data-ia-dono-example="nao"]').exists()).toBe(false);
      expect(vezes(wrapper.text(), 'Quanto custa esse?')).toBe(1);
    });

    it('o de cima não está na prévia: aparece como contexto, sem selo, com a resposta abaixo', async () => {
      const wrapper = await abrirNoFio('c-9');
      const cartao = wrapper.find('[data-ia-dono-example="resposta"]');

      expect(cartao.find('[data-ia-dono-reply-parent]').text()).toContain(
        '@ana'
      );
      expect(cartao.findAll('[data-ia-dono-reply-kind]')).toHaveLength(1);
      expect(cartao.find('[data-ia-dono-reply-group]').text()).toContain(
        'Também quero saber!'
      );
      expect(
        wrapper
          .find('[data-ia-dono-example="recebe"]')
          .find('[data-ia-dono-reply]')
          .exists()
      ).toBe(false);
    });

    it('sem resposta na prévia (flag desligada): nada aparece', async () => {
      const preview = vi.fn().mockResolvedValue({
        recebe: {
          author: 'carla',
          text: 'Qual o preço?',
          network: 'instagram',
        },
        nao: null,
      });
      const wrapper = montar({
        data: painel({ message: 'Oi!', para_quem: 'Quem perguntar o preço' }),
        preview,
      });
      await proximo(wrapper).trigger('click');
      await proximo(wrapper).trigger('click');
      await flushPromises();

      expect(wrapper.find('[data-ia-dono-example="resposta"]').exists()).toBe(
        false
      );
    });
  });

  it('prévia que falha: avisa e ainda deixa ligar', async () => {
    const wrapper = montar({
      data: painel({ message: 'Oi!', para_quem: 'Quem pedir o link' }),
    });
    await proximo(wrapper).trigger('click');
    await proximo(wrapper).trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-ia-dono-examples-failed]').exists()).toBe(true);
    expect(wrapper.find('[data-ia-dono-example="nao"]').exists()).toBe(false);
    expect(wrapper.find('[data-ia-dono-start]').element.disabled).toBe(false);
  });

  it('prévia sem resposta em 20 s: para de girar e cai no aviso de falha', async () => {
    vi.useFakeTimers();
    try {
      const wrapper = montar({
        data: painel({ message: 'Oi!', para_quem: 'Quem pedir o link' }),
        preview: vi.fn().mockReturnValue(new Promise(() => {})),
      });
      await proximo(wrapper).trigger('click');
      await proximo(wrapper).trigger('click');
      await flushPromises();
      expect(wrapper.find('[data-ia-dono-examples-loading]').exists()).toBe(
        true
      );

      await vi.advanceTimersByTimeAsync(20000);

      expect(wrapper.find('[data-ia-dono-examples-loading]').exists()).toBe(
        false
      );
      expect(wrapper.find('[data-ia-dono-examples-failed]').exists()).toBe(
        true
      );
    } finally {
      vi.useRealTimers();
    }
  });

  it('prévia velha que chega depois não cobre a nova', async () => {
    let velha;
    const preview = vi
      .fn()
      .mockReturnValueOnce(
        new Promise(resolve => {
          velha = resolve;
        })
      )
      .mockResolvedValueOnce({
        recebe: { author: 'nova', text: 'Tem link?', network: 'instagram' },
        nao: null,
      });
    const wrapper = montar({
      data: painel({ message: 'Oi!', para_quem: 'Quem pedir o preço' }),
      preview,
    });
    await proximo(wrapper).trigger('click');
    await proximo(wrapper).trigger('click');
    await wrapper.find('[data-ia-dono-previous]').trigger('click');
    await proximo(wrapper).trigger('click');
    await flushPromises();
    velha({
      recebe: { author: 'velha', text: 'Quanto?', network: 'instagram' },
      nao: null,
    });
    await flushPromises();

    expect(preview).toHaveBeenCalledTimes(2);
    const recebe = wrapper.find('[data-ia-dono-example="recebe"]').text();
    expect(recebe).toContain('@nova');
    expect(recebe).not.toContain('@velha');
  });

  it('frase padrão acompanha o idioma que chega depois de abrir a tela, enquanto o dono não a troca', async () => {
    const i18n = createI18n({
      legacy: false,
      locale: 'en',
      messages: { en, pt_BR: ptBR },
    });
    const wrapper = montar({
      i18n,
      data: painel({ message: 'Oi!', para_quem: 'Quem pedir', phrases: [] }),
    });
    i18n.global.locale.value = 'pt_BR';
    await proximo(wrapper).trigger('click');
    await proximo(wrapper).trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-ia-dono-phrase]').text()).toBe(
      'Te chamei no privado 😊'
    );
  });

  it('o "para quem" do cuidado novo também acompanha o idioma que chega depois', async () => {
    const i18n = createI18n({
      legacy: false,
      locale: 'en',
      messages: { en, pt_BR: ptBR },
    });
    const preview = vi.fn().mockResolvedValue(null);
    const wrapper = montar({
      i18n,
      preview,
      data: painel({ message: 'Oi!' }),
    });
    i18n.global.locale.value = 'pt_BR';
    await proximo(wrapper).trigger('click');
    await proximo(wrapper).trigger('click');

    expect(preview.mock.lastCall[0]).toBe('Quem quiser o que foi oferecido');
  });

  it('cuidado novo (o servidor manda frases vazias): vem a frase padrão e dá para ligar', async () => {
    const wrapper = montar({
      data: painel({
        message: 'Oi!',
        para_quem: 'Quem pedir o link',
        phrases: [],
      }),
    });
    await proximo(wrapper).trigger('click');
    await proximo(wrapper).trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-ia-dono-phrase]').text()).toBe(
      'Te chamei no privado 😊'
    );
    expect(wrapper.find('[data-ia-dono-phrase-field]').exists()).toBe(false);
    expect(wrapper.find('[data-ia-dono-start]').element.disabled).toBe(false);
    await wrapper.find('[data-ia-dono-start]').trigger('click');
    expect(wrapper.emitted('done')[0][0].phrase).toBe(
      'Te chamei no privado 😊'
    );
  });

  it('ligar emite done com a mensagem, o para quem e a frase mudada', async () => {
    const preview = vi.fn().mockResolvedValue({
      recebe: { sample: true },
      nao: null,
    });
    const wrapper = montar({
      data: painel({
        message: '  Oi! O link: loja.com ',
        para_quem: ' Quem pedir o link ',
      }),
      preview,
    });
    await proximo(wrapper).trigger('click');
    await proximo(wrapper).trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-ia-dono-phrase]').text()).toBe(
      'Te mandei no privado!'
    );
    await wrapper.find('[data-ia-dono-phrase-edit]').trigger('click');
    await wrapper.find('[data-ia-dono-phrase-field]').setValue('Já te chamei!');
    await wrapper.find('[data-ia-dono-start]').trigger('click');

    expect(wrapper.emitted('done')).toEqual([
      [
        {
          message: 'Oi! O link: loja.com',
          paraQuem: 'Quem pedir o link',
          phrase: 'Já te chamei!',
          escrita: { temas: [], ...semEscrita },
          quem: quem(),
          entrega: { delivery: 'direct', button: null, file: null },
          ligar: true,
        },
      ],
    ]);
  });

  it('passo anterior volta sem perder o que foi escrito', async () => {
    const wrapper = await noFim({ data: painel({ message: 'Oi!' }) });
    await wrapper.find('[data-ia-dono-previous]').trigger('click');

    expect(passo(wrapper)).toBe('2');
    expect(wrapper.find('[data-ia-dono-message]').element.value).toBe('Oi!');
  });
});
