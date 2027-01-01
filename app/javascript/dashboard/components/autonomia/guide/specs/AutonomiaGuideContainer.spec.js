import { defineComponent, h, ref } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import { useAlert } from 'dashboard/composables';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import AutonomiaGuideAPI from 'dashboard/api/autonomiaGuide';
import CentralDeAjudaAPI from 'dashboard/api/centralDeAjuda';
import {
  useAutonomiaGuideStore,
  motivoUtilizavel,
} from 'dashboard/store/modules/autonomiaGuide';
import { useTelaComGuia } from '../telaComGuia';
import AutonomiaGuideContainer from '../AutonomiaGuideContainer.vue';
import { declararContexto } from 'dashboard/composables/useContextoDaTela';
import { useObservarJanelas } from 'dashboard/composables/useJanelaAberta';
import {
  useGuiaPedido,
  usePedidoPendente,
} from 'dashboard/composables/useGuiaPedido';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
// Espião estável: `useRouter()` roda de novo a cada teste, e um `vi.fn()`
// novo a cada chamada não deixaria como afirmar QUAL rota o clique pediu.
const { routerPush, routerReplace, rotaAtual, abrirGuia, aoNavegar } =
  vi.hoisted(() => ({
    routerPush: vi.fn(),
    routerReplace: vi.fn(),
    rotaAtual: { name: 'home' },
    abrirGuia: vi.fn(),
    aoNavegar: [],
  }));
vi.mock('vue-router', () => ({
  NavigationFailureType: { duplicated: 16 },
  isNavigationFailure: (falha, tipo) => falha?.type === tipo,
  useRoute: () => rotaAtual,
  // Rota real do registro do Guia (ex.: 'labels_list'): resolve de verdade, para os testes de
  // navegação (#636) poderem afirmar que o clique leva ao alvo certo.
  useRouter: () => ({
    resolve: () => ({ matched: [{}] }),
    currentRoute: { value: { path: '/app/accounts/1/dashboard' } },
    push: routerPush,
    replace: routerReplace,
    afterEach: ouvir => {
      aoNavegar.push(ouvir);
      return () => aoNavegar.splice(aoNavegar.indexOf(ouvir), 1);
    },
  }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params) => ({ name, params }),
  }),
}));
// O painel aberto; `fecharGuia` fecha de verdade.
let mockPainel;
const fecharGuia = vi.fn();
vi.mock('dashboard/composables/usePainelDoGuia', () => ({
  usePainelDoGuia: () => {
    mockPainel = mockPainel || ref(true);
    return { aberto: mockPainel, abrir: abrirGuia, fechar: fecharGuia };
  },
}));
// A conta aberta: os testes de troca de conta mudam o valor.
let mockContaAtual;
// O Guia ligado na conta: o canal do Guia (#977) espera ele ligar.
let mockGuiaLigado;
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: getter => {
    if (getter === 'accounts/getAccount') {
      mockGuiaLigado = mockGuiaLigado || ref(true);
      return ref(() => ({
        autonomia_guide_available: mockGuiaLigado.value,
      }));
    }
    if (getter === 'getCurrentAccountId') {
      mockContaAtual = mockContaAtual || ref(1);
      return mockContaAtual;
    }
    // `accounts/isFeatureEnabledonAccount`: as telas usadas nestes testes exigem recurso ligado
    // na conta (#636 usa rotas reais do registro, e a maioria tem `gate` de feature). A conversa
    // por voz (#4086) nasce desligada: sem ela, o painel é o de sempre.
    return ref((conta, recurso) => recurso !== 'guia_por_voz');
  },
}));
// #697 — sugestões da tela aberta, a partir dos artigos da Central.
vi.mock('dashboard/api/centralDeAjuda', () => ({
  default: { get: vi.fn(() => Promise.resolve({ data: { capitulos: [] } })) },
}));
vi.mock('dashboard/api/autonomiaGuide', () => ({
  default: {
    chat: vi.fn(),
    resposta: vi.fn(),
    executarAcao: vi.fn(),
    recusarAcao: vi.fn(() => Promise.resolve()),
    enviarArquivo: vi.fn(),
    transcrever: vi.fn(),
    // #861 — sem conversa guardada, a não ser no teste que diz o contrário.
    conversaAtual: vi.fn(() => Promise.resolve({ data: {} })),
    conversa: vi.fn(),
    conversaDaAutomacao: vi.fn(() => Promise.resolve({ data: {} })),
    conversas: vi.fn(() => Promise.resolve({ data: { conversas: [] } })),
    apagarConversa: vi.fn(),
    // #933 — o que o Guia lembra.
    memorias: vi.fn(() =>
      Promise.resolve({
        data: { pessoais: [], corretora: [], pode_editar_corretora: true },
      })
    ),
    apagarMemoria: vi.fn(() => Promise.resolve({})),
    corrigirMemoria: vi.fn(),
  },
}));

// #572 — a pergunta abre um pedido, e a resposta se busca depois.
const pedidoAberto = () =>
  AutonomiaGuideAPI.chat.mockResolvedValue({
    data: { id: 'pedido-1', status: 'pending' },
  });

// A tela espera entre uma busca e outra; o relógio de teste anda por ela.
const esperarUmaBusca = () => vi.advanceTimersByTimeAsync(1500);

const perguntar = async (wrapper, texto) => {
  // O campo da conversa é o último: a lista do que o Guia anotou também tem um, para corrigir.
  const textarea = wrapper.findAll('textarea').at(-1);
  await textarea.setValue(texto);
  await textarea.trigger('keydown', { key: 'Enter' });
  await flushPromises();
  return textarea;
};

const ACAO = {
  nome: 'criar_funil',
  dados: { nome: 'Vendas' },
  descricao: {
    frase: 'Vou criar o funil Vendas.',
    detalhe: 'criar_funil(nome: "Vendas")',
  },
};

// `t` é substituível (revisão #637 do PR): a maioria dos testes só precisa da CHAVE de volta, mas
// o teste de interpolação do rótulo (`AUTONOMIA_GUIDE.GO_TO_SCREEN_NAMED`) precisa do texto FINAL,
// com `{rotulo}`/`{titulo}`/`{numero}` substituídos — senão duas chaves diferentes ("Ir para: X" e
// "Ir para a tela 2") virariam a mesma string e o teste não provaria nada.
const mountGuide = ({ t = key => key } = {}) =>
  mount(AutonomiaGuideContainer, {
    attachTo: document.body,
    global: {
      mocks: { $t: t },
      directives: { onClickOutside: {}, onClickaway: {}, dompurifyHtml: {} },
    },
  });

// Sem regex (proibido neste repositório): troca `{nome}` pelo valor via split/join.
const interpolar = (modelo, params) =>
  Object.entries(params || {}).reduce(
    (texto, [nome, valor]) => texto.split(`{${nome}}`).join(String(valor)),
    modelo
  );

// As MESMAS strings de `app/javascript/dashboard/i18n/locale/pt_BR/guia.json`, só para as chaves
// que os testes de interpolação usam — duplicar aqui é o preço de testar o texto final sem montar
// o vue-i18n de verdade.
const MENSAGENS_PT = {
  'AUTONOMIA_GUIDE.GO_TO_SCREEN_NAMED': 'Ir para: {rotulo}',
  'AUTONOMIA_GUIDE.GO_TO_SCREEN_NUMBERED': 'Ir para a tela {numero}',
  'AUTONOMIA_GUIDE.READ_ARTICLE_NAMED': 'Ler: {titulo}',
};

const tComInterpolacao = (chave, params) =>
  interpolar(MENSAGENS_PT[chave] || chave, params);

// Comparação EXATA, não `includes` (revisão #637 do PR): com `includes`, o botão
// "AUTONOMIA_GUIDE.GO_TO_SCREEN_NAMED" passaria também num `findByLabel(wrapper,
// 'AUTONOMIA_GUIDE.GO_TO_SCREEN')" — são chaves diferentes, e o teste não pegaria o rótulo trocado.
const findByLabel = (wrapper, chave) =>
  wrapper.findAll('button').find(botao => botao.text() === chave);

const comAcaoProposta = () => {
  const store = useAutonomiaGuideStore();
  store.addAssistantMessage({ content: 'Posso criar para você.', acao: ACAO });
  return store;
};

const ARTIGO = { ref: '02-04', titulo: 'Conectar o WhatsApp' };

const comArtigoLido = () => {
  const store = useAutonomiaGuideStore();
  store.addAssistantMessage({
    content: 'É em Configurações > Canais.',
    artigo: ARTIGO,
  });
  return store;
};

describe('AutonomiaGuideContainer', () => {
  let wrapper;

  beforeEach(() => {
    vi.useFakeTimers();
  });

  afterEach(() => {
    wrapper?.unmount();
    useAutonomiaGuideStore().reset();
    vi.clearAllMocks();
    vi.useRealTimers();
  });

  // Revisão do #908: um áudio que esperava a vez não pode sair na conta seguinte.
  it('recomeça o composer ao trocar de conta, descartando gravação e áudio na espera', async () => {
    wrapper = mountGuide();
    await flushPromises();
    const antes = wrapper.findComponent({ name: 'GuideComposer' }).vm.$.uid;

    mockContaAtual.value = 2;
    await flushPromises();

    const depois = wrapper.findComponent({ name: 'GuideComposer' }).vm.$.uid;
    expect(depois).not.toBe(antes);
    mockContaAtual.value = 1;
    await flushPromises();
  });

  it('clears the input as soon as the question enters the thread', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: { status: 'done', available: true, text: 'Assim.' },
    });
    wrapper = mountGuide();

    const textarea = await perguntar(wrapper, 'Como crio um funil?');

    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledOnce();
    expect(textarea.element.value).toBe('');

    await esperarUmaBusca();
    await flushPromises();
    expect(useAutonomiaGuideStore().messages).toHaveLength(2);
  });

  // #857 — o arquivo anexado vai junto de cada pergunta da conversa.
  it('sends the attached files with the question', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.enviarArquivo.mockResolvedValue({
      data: { signed_id: 'arquivo-1', nome: 'leads.csv' },
    });
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: { status: 'done', available: true, text: 'Li a planilha.' },
    });
    wrapper = mountGuide();

    const arquivo = new File(['nome'], 'leads.csv', { type: 'text/csv' });
    wrapper
      .findComponent({ name: 'GuideComposer' })
      .vm.$emit('anexar', arquivo);
    await flushPromises();
    await perguntar(wrapper, 'Resume a planilha');

    expect(AutonomiaGuideAPI.enviarArquivo).toHaveBeenCalledWith(arquivo);
    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledWith(
      expect.objectContaining({ arquivos: ['arquivo-1'] })
    );
  });

  // O Guia pode ler várias vezes antes de responder. Enquanto pensa, o pedido
  // está pendente, e a tela tem que continuar buscando — não desistir na
  // primeira nem mostrar resposta vazia.
  it('keeps asking while the guide is still working', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.resposta
      .mockResolvedValueOnce({ data: { status: 'pending' } })
      .mockResolvedValueOnce({
        data: { status: 'done', available: true, text: 'Você tem 48.' },
      });
    wrapper = mountGuide();

    await perguntar(wrapper, 'quantas conversas abertas eu tenho?');
    await esperarUmaBusca();
    await flushPromises();
    await esperarUmaBusca();
    await flushPromises();

    expect(AutonomiaGuideAPI.resposta).toHaveBeenCalledTimes(2);
    expect(AutonomiaGuideAPI.resposta).toHaveBeenCalledWith('pedido-1');
    // Pelo store: o texto da resposta é renderizado por `v-dompurify-html`, que
    // o teste substitui por uma diretiva vazia.
    expect(useAutonomiaGuideStore().messages[1].message.content).toBe(
      'Você tem 48.'
    );
  });

  // Painel fora da tela não quer mais a resposta. Sem isto a tela seguia
  // consultando o servidor por até três minutos, à toa (achado da revisão).
  it('stops asking once the panel is gone', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: { status: 'pending' },
    });
    wrapper = mountGuide();

    await perguntar(wrapper, 'me fala sobre minhas conversas');
    await esperarUmaBusca();
    await flushPromises();
    const antes = AutonomiaGuideAPI.resposta.mock.calls.length;

    wrapper.unmount();
    wrapper = null;
    await esperarUmaBusca();
    await flushPromises();
    await esperarUmaBusca();
    await flushPromises();

    expect(antes).toBe(1);
    expect(AutonomiaGuideAPI.resposta).toHaveBeenCalledTimes(1);
  });

  it('ignores a response that settles after starting a new conversation', async () => {
    pedidoAberto();
    let resolveResposta;
    AutonomiaGuideAPI.resposta.mockReturnValue(
      new Promise(resolve => {
        resolveResposta = resolve;
      })
    );
    wrapper = mountGuide();

    await perguntar(wrapper, 'resposta antiga');
    await esperarUmaBusca();
    await flushPromises();
    expect(AutonomiaGuideAPI.resposta).toHaveBeenCalledOnce();

    await wrapper.get('[data-novo-assunto]').trigger('click');
    resolveResposta({
      data: { status: 'done', available: true, text: 'Resposta antiga.' },
    });
    await flushPromises();

    expect(useAutonomiaGuideStore().messages).toHaveLength(0);
  });

  // Antes a falha era um aviso que sumia em segundos: quem voltava a olhar
  // via a pergunta sem resposta nenhuma. Agora ela fica escrita na conversa.
  it('writes the failure into the thread when the guide fails', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: { status: 'failed' },
    });
    wrapper = mountGuide();

    await perguntar(wrapper, 'me fala sobre minhas conversas');
    await esperarUmaBusca();
    await flushPromises();

    const { messages } = useAutonomiaGuideStore();
    expect(messages).toHaveLength(2);
    expect(messages[1].message.content).toBe('AUTONOMIA_GUIDE.ERROR');
  });

  it('writes the failure into the thread when the question never gets through', async () => {
    AutonomiaGuideAPI.chat.mockRejectedValue(new Error('rede'));
    wrapper = mountGuide();

    await perguntar(wrapper, 'oi');
    await flushPromises();

    expect(useAutonomiaGuideStore().messages[1].message.content).toBe(
      'AUTONOMIA_GUIDE.ERROR'
    );
  });

  // Antes do servidor aceitar a primeira, ainda não há trabalho para a segunda
  // entrar: o campo fica travado, com o aviso de enviando.
  it('keeps the field locked while the first question is not accepted yet', async () => {
    AutonomiaGuideAPI.chat.mockReturnValue(new Promise(() => {}));
    wrapper = mountGuide();
    const textarea = wrapper.find('textarea');

    await textarea.setValue('Primeira');
    await textarea.trigger('keydown', { key: 'Enter' });
    await flushPromises();

    expect(textarea.attributes('readonly')).toBeDefined();
    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.SENDING');
    expect(wrapper.text()).not.toContain('AUTONOMIA_GUIDE.WRITE_WHILE_WORKING');
  });

  // #3184 — o cartão diz que não tem desfazer, com ou sem o aviso do servidor.
  it('says the action cannot be undone, even with a server warning', async () => {
    const store = useAutonomiaGuideStore();
    store.addAssistantMessage({
      content: 'Posso apagar.',
      acao: {
        ...ACAO,
        descricao: { ...ACAO.descricao, aviso: 'Isto apaga o registro.' },
      },
    });
    wrapper = mountGuide();
    await flushPromises();

    const cartao = wrapper.get('[data-cartao-acao]');
    expect(cartao.text()).toContain('Isto apaga o registro.');
    expect(cartao.find('[data-sem-desfazer]').exists()).toBe(true);
  });

  // #4085 — apagar diz uma vez só que não tem volta. Depois do "Não", o vermelho sai,
  // e a frase junto do "Sim" continua dizendo.
  it('warns once about a deletion, and drops the red after a no', async () => {
    const store = useAutonomiaGuideStore();
    const descricao = { ...ACAO.descricao, aviso: 'Isto apaga de vez.' };
    store.addAssistantMessage({
      content: 'Posso apagar.',
      acao: { ...ACAO, nome: 'DELETE labels/:id', descricao },
    });
    wrapper = mountGuide();
    await flushPromises();

    expect(wrapper.get('[data-aviso]').text()).toBe(descricao.aviso);
    expect(wrapper.find('[data-sem-desfazer]').exists()).toBe(false);

    await findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CANCEL').trigger(
      'click'
    );
    await flushPromises();
    expect(wrapper.find('[data-aviso]').exists()).toBe(false);
    expect(wrapper.get('[data-sem-desfazer]').text()).toBe(
      'AUTONOMIA_GUIDE.ACTION_CARD.NO_UNDO_AFTER_NO'
    );
  });

  // #4085 — ligada a automação, o cartão continua dizendo como parar.
  it('keeps telling how to stop an automation after it is on', async () => {
    const store = useAutonomiaGuideStore();
    const aviso = 'Para parar, peça para desligar.';
    store.addAssistantMessage({
      content: 'Posso ligar.',
      acao: {
        ...ACAO,
        nome: 'POST autonomia/automacoes/:id/ligar',
        descricao: { ...ACAO.descricao, aviso },
      },
    });
    AutonomiaGuideAPI.executarAcao.mockResolvedValue({
      data: { mensagem: 'Pronto, feito.' },
    });
    wrapper = mountGuide();
    await flushPromises();

    await findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CONFIRM').trigger(
      'click'
    );
    await flushPromises();
    expect(wrapper.text()).toContain('Pronto, feito.');
    expect(wrapper.get('[data-aviso]').text()).toBe(aviso);
  });

  // #4085 — recusada na fila, ela não foi ligada: o aviso de que começa agora sai.
  it('drops the automation warning once a queued one is refused', async () => {
    const store = useAutonomiaGuideStore();
    store.addAssistantMessage({
      content: 'São 2 coisas.',
      acao: {
        ...ACAO,
        nome: 'POST autonomia/automacoes/:id/ligar',
        descricao: { ...ACAO.descricao, aviso: 'Começa a funcionar agora.' },
        fila: { posicao: 1, total: 2 },
      },
    });
    wrapper = mountGuide();
    await flushPromises();
    expect(wrapper.find('[data-aviso]').exists()).toBe(true);

    await findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CANCEL').trigger(
      'click'
    );
    await flushPromises();
    expect(wrapper.find('[data-aviso]').exists()).toBe(false);
  });

  // #4085 — junto do botão: quantas pessoas recebem e até quando dá para cancelar.
  it('says how many people get it and until when it can be cancelled', async () => {
    const store = useAutonomiaGuideStore();
    const alcance = 'Vai para até 1.284 pessoas.';
    const volta = 'Dá para cancelar até a hora do envio.';
    store.addAssistantMessage({
      content: 'Confira.',
      acao: { ...ACAO, descricao: { ...ACAO.descricao, alcance, volta } },
    });
    wrapper = mountGuide();
    await flushPromises();

    const frase = () => wrapper.get('[data-sem-desfazer]').text();
    expect(frase()).toBe(`${alcance} ${volta}`);

    // Nada saiu: não há o que cancelar.
    await findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CANCEL').trigger(
      'click'
    );
    await flushPromises();
    expect(frase()).toBe('AUTONOMIA_GUIDE.ACTION_CARD.AFTER_NO');
  });

  // #4085 — faltando o público, o botão principal resolve e o "Sim" não aparece.
  it('leads to the fix instead of offering confirm when something is missing', async () => {
    const store = useAutonomiaGuideStore();
    const conserto = {
      falta: 'Falta escolher quem vai receber.',
      rotulo: 'Dizer quem recebe',
      pedido: 'Quais públicos?',
    };
    store.addAssistantMessage({
      content: 'Falta dizer quem recebe.',
      acao: { ...ACAO, descricao: { ...ACAO.descricao, conserto } },
    });
    pedidoAberto();
    wrapper = mountGuide();
    await flushPromises();

    expect(findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CONFIRM')).toBeFalsy();
    expect(wrapper.get('[data-sem-desfazer]').text()).toBe(conserto.falta);
    expect(wrapper.find('[data-mesmo-assim]').exists()).toBe(false);

    store.addAssistantMessage({ content: 'Um aviso do Guia.' });
    await flushPromises();

    await findByLabel(wrapper, conserto.rotulo).trigger('click');
    await flushPromises();

    expect(AutonomiaGuideAPI.executarAcao).not.toHaveBeenCalled();
    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledOnce();
    expect(wrapper.text()).toContain(conserto.pedido);
    expect(findByLabel(wrapper, conserto.rotulo)).toBeFalsy();
    expect(wrapper.get('[data-cartao-acao]').classes()).not.toContain(
      'border-n-amber-7'
    );
  });

  it('com poucos números para escolher, cada um é um botão e um toque responde', async () => {
    const store = useAutonomiaGuideStore();
    const opcoes = ['Loja Centro', 'Loja Norte'].map(rotulo => ({
      rotulo,
      pedido: `Quero que saia pelo número ${rotulo}.`,
    }));
    const conserto = {
      falta: 'De qual número a campanha sai?',
      rotulo: 'Escolher o número',
      pedido: 'Quais eu posso usar?',
      opcoes,
    };
    store.addAssistantMessage({
      content: 'Falta o número.',
      acao: { ...ACAO, descricao: { ...ACAO.descricao, conserto } },
    });
    pedidoAberto();
    wrapper = mountGuide();
    await flushPromises();

    expect(wrapper.find('[data-conserto]').exists()).toBe(false);
    const botoes = wrapper.findAll('[data-opcao]');
    expect(botoes.map(botao => botao.text())).toEqual([
      'Loja Centro',
      'Loja Norte',
    ]);

    await botoes[1].trigger('click');
    await flushPromises();

    expect(AutonomiaGuideAPI.executarAcao).not.toHaveBeenCalled();
    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledOnce();
    expect(wrapper.text()).toContain(opcoes[1].pedido);
    expect(wrapper.find('[data-opcao]').exists()).toBe(false);
  });

  // #4085 — a etiqueta sem ninguém hoje pode ganhar gente até a hora marcada.
  it('still lets the person keep the schedule when the fix is optional', async () => {
    const store = useAutonomiaGuideStore();
    const conserto = {
      falta: 'Hoje ninguém receberia esta campanha.',
      rotulo: 'Dizer quem recebe',
      pedido: 'Quais públicos?',
      mesmo_assim: 'Agendar mesmo assim',
    };
    store.addAssistantMessage({
      content: 'Hoje ninguém receberia.',
      acao: { ...ACAO, descricao: { ...ACAO.descricao, conserto } },
    });
    AutonomiaGuideAPI.executarAcao.mockResolvedValue({
      data: { mensagem: 'Pronto, feito.' },
    });
    wrapper = mountGuide();
    await flushPromises();

    // Raro: vem por último, depois do "Não".
    expect(
      wrapper
        .findAll('[data-cartao-acao] button')
        .at(-1)
        .attributes('data-mesmo-assim')
    ).toBeDefined();

    await findByLabel(wrapper, conserto.mesmo_assim).trigger('click');
    await flushPromises();

    expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledOnce();
  });

  // #4085 — a pessoa leu "às 10h" e só tocou às 10h20: nada sai sem ela escolher.
  describe('quando a hora marcada já passou', () => {
    const conserto = {
      falta: 'A hora marcada já passou. Mando agora?',
      rotulo: 'Escolher outra hora',
      pedido: 'Quero escolher outra hora para a campanha "Natal".',
      nao: 'Não mandar',
      mesmo_assim: 'Mandar agora',
      agora: true,
    };
    const CAMPANHA = {
      nome: 'POST campaigns',
      dados: { corpo: { title: 'Natal' } },
      descricao: { frase: 'Mandar às 10h.', volta: 'Dá para cancelar.' },
    };
    const depois = () =>
      vi.spyOn(Date, 'now').mockReturnValue(Date.now() + 1000);
    const tocarTarde = async (extra = {}) => {
      const store = useAutonomiaGuideStore();
      store.addAssistantMessage({
        content: 'Confira.',
        acao: { ...CAMPANHA, ...extra },
        pedidoId: 'p1',
      });
      // O que ela escreveu antes do toque não responde à pergunta nova.
      store.addUserMessage('Vou ver com o time.');
      AutonomiaGuideAPI.executarAcao.mockRejectedValueOnce({
        response: {
          status: 422,
          data: {
            acao_estado: 'hora_passou',
            error: conserto.falta,
            descricao: { frase: 'Mandar às 10h.', conserto },
          },
        },
      });
      wrapper = mountGuide();
      await flushPromises();
      await findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CONFIRM').trigger(
        'click'
      );
      await flushPromises();
    };

    it('troca o "Sim" pelos dois caminhos e não promete mais cancelar', async () => {
      await tocarTarde();

      expect(
        findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CONFIRM')
      ).toBeFalsy();
      expect(wrapper.get('[data-sem-desfazer]').text()).toBe(conserto.falta);
      expect(wrapper.text()).not.toContain('Dá para cancelar.');
      expect(findByLabel(wrapper, conserto.rotulo)).toBeTruthy();
      expect(findByLabel(wrapper, conserto.mesmo_assim)).toBeTruthy();
      expect(findByLabel(wrapper, conserto.nao)).toBeTruthy();
    });

    it.each([
      ['baixa, a frase rola e o aviso diz para quem vai', 439, true],
      ['alta, a frase fica à vista e o aviso só pergunta', 440, false],
    ])('numa tela %s', async (_, altura, comQuem) => {
      class ComAltura {
        constructor(avisar) {
          this.avisar = avisar;
        }

        observe(target) {
          const tamanho = [{ inlineSize: 360, blockSize: altura }];
          this.avisar([
            {
              target,
              borderBoxSize: tamanho,
              contentBoxSize: tamanho,
              contentRect: { width: 360, height: altura },
            },
          ]);
        }

        disconnect() {
          this.avisar = null;
        }
      }
      vi.stubGlobal('ResizeObserver', ComAltura);
      const comNome = {
        ...conserto,
        sem_a_frase: 'Vai para até 96 pessoas com a etiqueta "vip".',
      };
      useAutonomiaGuideStore().addAssistantMessage({
        content: 'Confira.',
        acao: {
          ...CAMPANHA,
          descricao: { frase: 'Mandar às 10h.', conserto: comNome },
        },
        pedidoId: 'p1',
      });
      wrapper = mountGuide();
      await flushPromises();
      vi.unstubAllGlobals();

      expect(wrapper.get('[data-sem-desfazer]').text()).toBe(
        comQuem ? comNome.sem_a_frase : conserto.falta
      );
    });

    it('"Mandar agora" vai uma vez só, e o cartão deixa de falar na hora velha', async () => {
      await tocarTarde();
      AutonomiaGuideAPI.executarAcao.mockResolvedValue({
        data: {
          mensagem: 'Feito.',
          descricao: { frase: 'Mandar agora mesmo.' },
        },
      });
      const mandar = () => findByLabel(wrapper, conserto.mesmo_assim);

      // O segundo toque de um toque duplo no "Sim" cai aqui, e não vale.
      await mandar().trigger('click');
      expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledOnce();

      const relogio = depois();
      const botao = mandar();
      await botao.trigger('click');
      await botao.trigger('click');
      relogio.mockRestore();
      await flushPromises();

      expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledTimes(2);
      expect(AutonomiaGuideAPI.executarAcao).toHaveBeenLastCalledWith({
        acao: CAMPANHA.nome,
        dados: CAMPANHA.dados,
        pedidoId: 'p1',
        agora: true,
      });
      const cartao = wrapper.get('[data-cartao-acao]').text();
      expect(cartao).toContain('Mandar agora mesmo.');
      expect(cartao).not.toContain('10h');
    });

    it('"Escolher outra hora" segue na conversa, e a próxima da fila aparece', async () => {
      await tocarTarde({
        fila: {
          posicao: 1,
          total: 2,
          proximas: [
            {
              pedido_id: 'p2',
              nome: 'apagar_etiqueta',
              dados: { id: 3 },
              descricao: { frase: 'Vou apagar a etiqueta antiga.' },
              fila: { posicao: 2, total: 2 },
            },
          ],
        },
      });
      const relogio = depois();
      await findByLabel(wrapper, conserto.rotulo).trigger('click');
      await flushPromises();
      relogio.mockRestore();

      expect(wrapper.text()).toContain(conserto.pedido);
      expect(AutonomiaGuideAPI.recusarAcao).toHaveBeenCalledWith('p1');
      expect(findByLabel(wrapper, conserto.mesmo_assim)).toBeFalsy();
      expect(wrapper.text()).toContain('Vou apagar a etiqueta antiga.');
      expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledOnce();
    });

    it('"Escolher outra hora" e a hora nova são do primeiro cartão: o seguinte segue perguntando quem recebe', async () => {
      const semPublico = {
        falta: 'Falta dizer quem recebe.',
        rotulo: 'Dizer quem recebe',
        pedido: 'Quero dizer quem recebe.',
      };
      await tocarTarde({
        fila: {
          posicao: 1,
          total: 2,
          proximas: [
            {
              ...CAMPANHA,
              pedido_id: 'p2',
              dados: { corpo: { title: 'Ano novo' } },
              descricao: { frase: 'Mandar?', conserto: semPublico },
              fila: { posicao: 2, total: 2 },
            },
          ],
        },
      });
      const relogio = depois();
      await findByLabel(wrapper, conserto.rotulo).trigger('click');
      relogio.mockRestore();
      await flushPromises();
      const store = useAutonomiaGuideStore();
      store.addUserMessage('Amanhã às 15h');
      await flushPromises();
      expect(findByLabel(wrapper, semPublico.rotulo)).toBeTruthy();

      store.addUserMessage(semPublico.pedido);
      await flushPromises();
      expect(findByLabel(wrapper, semPublico.rotulo)).toBeFalsy();
    });

    // #4212 — em vez de tocar em "Escolher outra hora", ela escreve a hora nova.
    describe('a mesma ação volta corrigida, com a que esperava', () => {
      const PROXIMA = {
        pedido_id: 'p2',
        nome: 'apagar_etiqueta',
        dados: { id: 3 },
        descricao: { frase: 'Vou apagar a etiqueta antiga.' },
        fila: { posicao: 2, total: 2 },
      };
      const fila = { posicao: 1, total: 2, proximas: [PROXIMA] };
      const CORRIGIDA = {
        ...CAMPANHA,
        descricao: { frase: 'Mandar amanhã às 15h.' },
        no_lugar_de: ['p1'],
        fila,
      };
      const cartoes = () => wrapper.findAll('[data-cartao-acao]');
      const conferir = async () => {
        await flushPromises();
        expect(cartoes()).toHaveLength(2);
        expect(cartoes()[0].findAll('button')).toHaveLength(0);
        expect(cartoes()[0].classes('border-n-amber-7')).toBe(false);
        // Ela não disse "Não" a este.
        expect(cartoes()[0].text()).not.toContain(
          'AUTONOMIA_GUIDE.ACTION.CANCELLED'
        );
        expect(cartoes()[1].text()).toContain('Mandar amanhã às 15h.');

        AutonomiaGuideAPI.executarAcao.mockResolvedValue({
          data: { mensagem: 'Agendada.' },
        });
        const relogio = depois();
        await findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CONFIRM').trigger(
          'click'
        );
        await flushPromises();
        relogio.mockRestore();

        expect(cartoes()).toHaveLength(3);
        expect(cartoes()[2].text()).toContain('Vou apagar a etiqueta antiga.');
        expect(cartoes()[2].findAll('button').length).toBeGreaterThan(0);
        expect(AutonomiaGuideAPI.recusarAcao).not.toHaveBeenCalled();
      };

      it('na hora', async () => {
        await tocarTarde({ fila });
        const store = useAutonomiaGuideStore();
        store.addUserMessage('Amanhã às 15h');
        store.addAssistantMessage({
          content: 'Confira.',
          acao: CORRIGIDA,
          pedidoId: 'p3',
        });
        expect(store.messages.find(m => m.pedidoId === 'p1')).toMatchObject({
          acaoEstado: 'cancelada',
          acaoSubstituida: true,
          acao: { fila: { proximas: [] } },
        });

        await conferir();
      });

      it('ao reabrir a conversa', async () => {
        const turno = (pedidoId, pergunta, acao, estado = null) => ({
          pedido_id: pedidoId,
          pergunta,
          status: 'done',
          resposta: 'Confira.',
          acao,
          acao_estado: estado,
        });
        const antiga = {
          ...CAMPANHA,
          descricao: { frase: 'Mandar às 10h.', conserto },
          fila: { posicao: 1, total: 2 },
        };
        useAutonomiaGuideStore().hidratar({
          id: 9,
          turnos: [
            turno('p1', 'Manda e apaga', antiga, 'cancelada'),
            turno('p3', 'Amanhã às 15h', CORRIGIDA),
          ],
        });
        wrapper = mountGuide();

        await conferir();
      });

      // A aba ficou aberta com o cartão antigo; a correção foi pedida em outra.
      it('o toque numa aba atrasada não manda nada e traz o cartão novo', async () => {
        await tocarTarde({ fila });
        useAutonomiaGuideStore().definirConversa(9);
        const turno = (pedidoId, acao, estado = null) => ({
          pedido_id: pedidoId,
          pergunta: `Pergunta ${pedidoId}`,
          status: 'done',
          resposta: 'Confira.',
          acao,
          acao_estado: estado,
        });
        AutonomiaGuideAPI.conversa.mockResolvedValueOnce({
          data: {
            id: 9,
            turnos: [
              turno(
                'p1',
                { ...CAMPANHA, fila: { posicao: 1, total: 2 } },
                'cancelada'
              ),
              turno('p3', CORRIGIDA),
            ],
          },
        });
        AutonomiaGuideAPI.executarAcao.mockRejectedValueOnce({
          response: {
            status: 409,
            data: {
              acao_estado: 'corrigida',
              error: 'Isto mudou.',
              conversa_id: 9,
            },
          },
        });
        const relogio = depois();
        await findByLabel(wrapper, conserto.mesmo_assim).trigger('click');
        await flushPromises();
        relogio.mockRestore();

        expect(AutonomiaGuideAPI.conversa).toHaveBeenCalledExactlyOnceWith(9);
        await conferir();
      });

      it('a que esperava voltou completa: ela não aparece de novo na fila antiga', async () => {
        const store = useAutonomiaGuideStore();
        store.addAssistantMessage({
          content: 'Confira.',
          acao: { ...CAMPANHA, descricao: { frase: 'Mandar hoje.' }, fila },
          pedidoId: 'p1',
        });
        store.addAssistantMessage({
          content: 'Confira.',
          acao: {
            nome: 'apagar_etiqueta',
            dados: { id: 3 },
            descricao: { frase: 'Vou apagar a etiqueta certa.' },
            no_lugar_de: ['p2'],
          },
          pedidoId: 'p3',
        });
        wrapper = mountGuide();
        await flushPromises();
        AutonomiaGuideAPI.executarAcao.mockResolvedValue({
          data: { mensagem: 'Agendada.' },
        });
        expect(cartoes()[0].findAll('button').length).toBeGreaterThan(0);
        await findByLabel(
          cartoes()[0],
          'AUTONOMIA_GUIDE.ACTION.CONFIRM'
        ).trigger('click');
        await flushPromises();

        expect(cartoes()).toHaveLength(2);
        expect(cartoes()[1].text()).toContain('Vou apagar a etiqueta certa.');
        expect(wrapper.text()).not.toContain('Vou apagar a etiqueta antiga.');
      });

      it('a antiga foi confirmada antes: a corrigida chega parada, sem perguntar', async () => {
        useAutonomiaGuideStore().addAssistantMessage({
          content: 'Confira.',
          acao: {
            ...CAMPANHA,
            descricao: { frase: 'Mandar amanhã às 15h.' },
            ja_foi: true,
          },
          pedidoId: 'p3',
        });
        wrapper = mountGuide();
        await flushPromises();

        expect(cartoes()[0].classes('border-n-amber-7')).toBe(false);
        expect(cartoes()[0].text()).toContain(
          'AUTONOMIA_GUIDE.ACTION.ALREADY_SENT'
        );
        expect(cartoes()[0].text()).not.toContain(
          'AUTONOMIA_GUIDE.ACTION.CANCELLED'
        );
        // O botão diz o que faz: ela não toca achando que muda a hora.
        expect(cartoes()[0].text()).toContain(
          'AUTONOMIA_GUIDE.ACTION.AGAIN_NO_UNDO'
        );
        expect(
          findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.SEND_AGAIN')
        ).toBeTruthy();
      });

      it('a parada leva à campanha que já existe, e mandar as duas fica embaixo', async () => {
        useAutonomiaGuideStore().addAssistantMessage({
          content: 'Confira.',
          acao: {
            ...CAMPANHA,
            descricao: { frase: 'Mandar amanhã às 15h.', volta: 'Dá.' },
            ja_foi: true,
            onde_ver: { route_name: 'campaigns_journey_index', params: {} },
          },
          pedidoId: 'p3',
        });
        wrapper = mountGuide();
        await flushPromises();

        const botoes = cartoes()[0].findAll('button');
        expect(botoes.map(botao => botao.text())).toEqual([
          'AUTONOMIA_GUIDE.ACTION.SEE_CAMPAIGN',
          'AUTONOMIA_GUIDE.ACTION.SEND_AGAIN',
        ]);
        // Agendada dá para cancelar: não assusta.
        expect(cartoes()[0].text()).not.toContain('AGAIN_NO_UNDO');
        await botoes[0].trigger('click');
        expect(routerPush).toHaveBeenCalledWith(
          expect.objectContaining({ name: 'campaigns_journey_index' })
        );
        expect(AutonomiaGuideAPI.executarAcao).not.toHaveBeenCalled();
      });

      describe('duas paradas', () => {
        const parada = (frase, posicao) => ({
          ...CAMPANHA,
          descricao: { frase },
          ja_foi: true,
          onde_ver: { route_name: 'campaigns_journey_index', params: {} },
          fila: { posicao, total: 2 },
        });
        const chegar = () => {
          const primeira = parada('Mandar o Natal.', 1);
          primeira.fila.proximas = [
            { ...parada('Mandar o Ano Novo.', 2), pedido_id: 'p4' },
          ];
          useAutonomiaGuideStore().addAssistantMessage({
            content: 'Confira.',
            acao: primeira,
            pedidoId: 'p3',
          });
        };

        it('aparecem juntas, cada uma com os botões dela', async () => {
          chegar();
          wrapper = mountGuide();
          await flushPromises();

          expect(cartoes()).toHaveLength(2);
          expect(cartoes()[1].text()).toContain('Mandar o Ano Novo.');
          cartoes().forEach(cartao =>
            expect(cartao.findAll('button').map(botao => botao.text())).toEqual(
              [
                'AUTONOMIA_GUIDE.ACTION.SEE_CAMPAIGN',
                'AUTONOMIA_GUIDE.ACTION.SEND_AGAIN',
              ]
            )
          );
        });

        // Cada fala começa 900 abaixo da anterior.
        const medir = () => {
          const conversa = wrapper.find('[role="log"]').element;
          Object.defineProperties(conversa, {
            scrollHeight: { value: 5000 },
            clientHeight: { value: 500 },
          });
          vi.spyOn(
            Element.prototype,
            'getBoundingClientRect'
          ).mockImplementation(function medida() {
            if (this === conversa) return { top: 0, bottom: 500 };
            const falas = [...conversa.querySelectorAll('[data-fala]')];
            const top = 900 * (falas.indexOf(this) + 1) - conversa.scrollTop;
            return { top, bottom: top + 800 };
          });
          return conversa;
        };
        afterEach(() => vi.restoreAllMocks());

        it('a conversa chega no começo da primeira, e o toque nela não a tira do lugar', async () => {
          wrapper = mountGuide();
          await flushPromises();
          const conversa = medir();
          chegar();
          await flushPromises();
          expect(conversa.scrollTop).toBe(884);

          AutonomiaGuideAPI.executarAcao.mockResolvedValueOnce({
            data: { acao_estado: 'feita', mensagem: 'Pronto.' },
          });
          await cartoes()[0].findAll('button')[1].trigger('click');
          await flushPromises();
          expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledOnce();
          expect(conversa.scrollTop).toBe(884);
        });

        it('aberta pelo histórico, com o mesmo tamanho da anterior, também', async () => {
          const store = useAutonomiaGuideStore();
          store.addUserMessage('um');
          store.addAssistantMessage({ content: 'dois' });
          store.addUserMessage('três');
          wrapper = mountGuide();
          await flushPromises();
          const conversa = medir();
          const proximas = [
            { ...parada('Mandar o Ano Novo.', 2), pedido_id: 'p4' },
          ];
          const acao = parada('Mandar o Natal.', 1);
          store.hidratar({
            id: 7,
            turnos: [
              {
                pedido_id: 'p3',
                status: 'done',
                pergunta: 'manda as duas',
                resposta: 'Confira.',
                acao: { ...acao, fila: { ...acao.fila, proximas } },
              },
            ],
          });
          await flushPromises();
          expect(cartoes()).toHaveLength(2);
          expect(conversa.scrollTop).toBe(884);
        });

        it('atrás da que a pessoa acabou de responder, o desfecho dela continua à vista', async () => {
          const store = useAutonomiaGuideStore();
          const primeira = {
            ...CAMPANHA,
            descricao: { frase: 'Mandar a Páscoa.' },
            fila: {
              posicao: 1,
              total: 3,
              proximas: [2, 3].map(posicao => ({
                ...parada(`Mandar a ${posicao}.`, posicao),
                pedido_id: `f${posicao}`,
              })),
            },
          };
          store.addAssistantMessage({
            content: 'Confira.',
            acao: primeira,
            pedidoId: 'f1',
          });
          wrapper = mountGuide();
          await flushPromises();
          const conversa = medir();
          conversa.scrollTop = 900;
          AutonomiaGuideAPI.executarAcao.mockResolvedValueOnce({
            data: { acao_estado: 'feita', mensagem: 'Pronto.' },
          });
          await findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CONFIRM').trigger(
            'click'
          );
          await flushPromises();
          expect(cartoes()).toHaveLength(3);
          // A segunda fala vai de 1800 a 2600: entra o preciso, e não o fim da conversa (5000).
          expect(conversa.scrollTop).toBe(2116);
        });
      });

      it('o toque no cartão que mudou de conversa abre a conversa nova', async () => {
        const store = useAutonomiaGuideStore();
        store.definirConversa(9);
        store.addAssistantMessage({
          content: 'Confira.',
          acao: { ...CAMPANHA, descricao: { frase: 'Mandar hoje.' } },
          pedidoId: 'p1',
        });
        wrapper = mountGuide();
        await flushPromises();
        AutonomiaGuideAPI.conversa.mockResolvedValue({
          data: { id: 12, turnos: [] },
        });
        AutonomiaGuideAPI.executarAcao.mockRejectedValueOnce({
          response: {
            status: 409,
            data: { acao_estado: 'corrigida', conversa_id: 12 },
          },
        });
        await findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CONFIRM').trigger(
          'click'
        );
        await flushPromises();
        expect(AutonomiaGuideAPI.conversa).toHaveBeenCalledExactlyOnceWith(12);
      });

      it.each([
        [12, 'MOVED', ['AUTONOMIA_GUIDE.ACTION.SEE_NEW_CARD']],
        [null, 'MOVED_GONE', []],
        [
          null,
          'MOVED_DONE',
          ['AUTONOMIA_GUIDE.ACTION.SEE_CAMPAIGN'],
          { route_name: 'campaigns_journey_index', params: {} },
        ],
      ])(
        'reaberto, o que mudou de conversa (%s) diz %s, sem o "Sim"',
        async (id, frase, botoes, ondeVer) => {
          useAutonomiaGuideStore().addAssistantMessage({
            content: 'Confira.',
            acao: {
              ...CAMPANHA,
              mudou: { conversa_id: id, onde_ver: ondeVer },
            },
            acaoEstado: 'cancelada',
            pedidoId: 'p1',
          });
          wrapper = mountGuide();
          await flushPromises();
          expect(cartoes()[0].find('[data-mudou]').text()).toBe(
            `AUTONOMIA_GUIDE.ACTION.${frase}`
          );
          expect(
            cartoes()[0]
              .findAll('button')
              .map(botao => botao.text())
          ).toEqual(botoes);
        }
      );

      it('a parada cuja hora passou no toque pergunta como as outras, também depois do "Não"', async () => {
        useAutonomiaGuideStore().addAssistantMessage({
          content: 'Confira.',
          acao: { ...CAMPANHA, ja_foi: true },
          pedidoId: 'p3',
        });
        AutonomiaGuideAPI.executarAcao.mockRejectedValueOnce({
          response: {
            status: 422,
            data: {
              acao_estado: 'hora_passou',
              error: conserto.falta,
              descricao: { frase: 'Mandar às 10h.', conserto },
            },
          },
        });
        AutonomiaGuideAPI.recusarAcao.mockResolvedValue({});
        wrapper = mountGuide();
        await flushPromises();
        const relogio = depois();
        await findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.SEND_AGAIN').trigger(
          'click'
        );
        await flushPromises();
        relogio.mockRestore();
        expect(findByLabel(wrapper, conserto.rotulo)).toBeTruthy();

        const maisTarde = vi
          .spyOn(Date, 'now')
          .mockReturnValue(Date.now() + 5000);
        await findByLabel(wrapper, conserto.nao).trigger('click');
        await flushPromises();
        maisTarde.mockRestore();

        expect(cartoes()[0].text()).toContain(
          'AUTONOMIA_GUIDE.ACTION.CANCELLED'
        );
        expect(cartoes()[0].text()).not.toContain(
          'AUTONOMIA_GUIDE.ACTION.ALREADY_SENT'
        );
      });

      it('parada e ainda falta algo: diz por que parou, sem pergunta nem botão', async () => {
        useAutonomiaGuideStore().addAssistantMessage({
          content: 'Confira.',
          acao: {
            ...CAMPANHA,
            descricao: {
              frase: 'Mandar amanhã às 15h.',
              conserto: { falta: 'Falta o número.', rotulo: 'Escolher' },
            },
            ja_foi: true,
          },
          pedidoId: 'p3',
        });
        wrapper = mountGuide();
        await flushPromises();

        expect(cartoes()[0].text()).toContain(
          'AUTONOMIA_GUIDE.ACTION.ALREADY_SENT'
        );
        expect(cartoes()[0].text()).not.toContain('Falta o número.');
        expect(cartoes()[0].findAll('button')).toHaveLength(0);
      });
    });
  });

  it('sends a single request when confirm is clicked twice', async () => {
    comAcaoProposta();
    AutonomiaGuideAPI.executarAcao.mockReturnValue(new Promise(() => {}));
    wrapper = mountGuide();
    await flushPromises();

    const confirmar = findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CONFIRM');
    await confirmar.trigger('click');
    await confirmar.trigger('click');
    await flushPromises();

    expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledOnce();
  });

  // #2889: a tela que embute o Guia lê de novo o que a ação confirmada mudou.
  it('tells the host screen which action the person confirmed', async () => {
    comAcaoProposta();
    AutonomiaGuideAPI.executarAcao.mockResolvedValue({
      data: { mensagem: 'Pronto, feito.' },
    });
    wrapper = mountGuide();
    await flushPromises();

    await findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CONFIRM').trigger(
      'click'
    );
    await flushPromises();

    expect(wrapper.emitted('acaoConfirmada')).toEqual([[ACAO.nome]]);
  });

  it('does not tell the host screen when the action failed', async () => {
    comAcaoProposta();
    AutonomiaGuideAPI.executarAcao.mockRejectedValue({
      response: { data: { error: 'Este funil não existe mais.' } },
    });
    wrapper = mountGuide();
    await flushPromises();

    await findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CONFIRM').trigger(
      'click'
    );
    await flushPromises();

    expect(wrapper.emitted('acaoConfirmada')).toBeUndefined();
  });

  it('warns instead of losing the outcome when the record is gone', async () => {
    const store = comAcaoProposta();
    let resolverAcao;
    AutonomiaGuideAPI.executarAcao.mockReturnValue(
      new Promise(resolve => {
        resolverAcao = resolve;
      })
    );
    wrapper = mountGuide();
    await flushPromises();

    await findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CONFIRM').trigger(
      'click'
    );
    // "Nova conversa" durante a execução: o cartão que mostraria o desfecho
    // deixa de existir, mas a ação já rodou no servidor.
    store.reset();
    resolverAcao({ data: { mensagem: 'Pronto, feito.' } });
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith('AUTONOMIA_GUIDE.ACTION.LOST');
  });

  it('hides a platform error that carries an HTTP status', async () => {
    comAcaoProposta();
    AutonomiaGuideAPI.executarAcao.mockRejectedValue({
      response: { data: { error: 'A plataforma respondeu 422.' } },
    });
    wrapper = mountGuide();
    await flushPromises();

    await findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CONFIRM').trigger(
      'click'
    );
    await flushPromises();

    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.ACTION.FAILED_GENERIC');
    expect(wrapper.text()).not.toContain('422');
  });

  it('keeps a readable platform error', async () => {
    comAcaoProposta();
    AutonomiaGuideAPI.executarAcao.mockRejectedValue({
      response: { data: { error: 'Este funil não existe mais.' } },
    });
    wrapper = mountGuide();
    await flushPromises();

    await findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CONFIRM').trigger(
      'click'
    );
    await flushPromises();

    expect(wrapper.text()).toContain('Este funil não existe mais.');
  });

  // Revisão da #861: a ação já foi feita em outra aba. O servidor recusa e
  // devolve o resultado guardado; o cartão mostra feita, sem botões.
  it('marks the action as done when the server says it was already done', async () => {
    comAcaoProposta();
    AutonomiaGuideAPI.executarAcao.mockRejectedValue({
      response: {
        status: 409,
        data: {
          error: 'Isto já foi feito.',
          acao_estado: 'feita',
          mensagem: 'Pronto, feito.',
        },
      },
    });
    wrapper = mountGuide();
    await flushPromises();

    await findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CONFIRM').trigger(
      'click'
    );
    await flushPromises();

    expect(useAutonomiaGuideStore().messages[0]).toMatchObject({
      acaoEstado: 'feita',
      acaoResultado: 'Pronto, feito.',
    });
    expect(findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CONFIRM')).toBeFalsy();
  });

  // #4083: nem o servidor sabe se a mensagem saiu. Nada de "falhou": a frase e
  // o botão que abre a conversa.
  it('sem certeza, o cartão mostra a frase e abre a conversa', async () => {
    comAcaoProposta();
    AutonomiaGuideAPI.executarAcao.mockRejectedValue({
      response: {
        status: 409,
        data: {
          acao_estado: 'sem_certeza',
          tela: {
            route_name: 'inbox_conversation',
            params: { conversation_id: '12' },
          },
        },
      },
    });
    wrapper = mountGuide();
    await flushPromises();

    await findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CONFIRM').trigger(
      'click'
    );
    await flushPromises();

    const cartao = wrapper.get('[data-cartao-acao]');
    expect(cartao.text()).toContain(
      'AUTONOMIA_GUIDE.ACTION.NOT_SURE_CONVERSATION'
    );
    expect(cartao.text()).not.toContain('AUTONOMIA_GUIDE.ACTION_CARD.TITLE');
    expect(findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CONFIRM')).toBeFalsy();
    await findByLabel(
      wrapper,
      'AUTONOMIA_GUIDE.ACTION.OPEN_CONVERSATION'
    ).trigger('click');
    expect(routerPush).toHaveBeenCalledWith(
      expect.objectContaining({ name: 'inbox_conversation' })
    );
  });

  it('enquanto confere, diz isso e não mostra botão nem título', async () => {
    useAutonomiaGuideStore().addAssistantMessage({
      content: 'Posso criar para você.',
      acao: ACAO,
      pedidoId: 'p1',
    });
    AutonomiaGuideAPI.executarAcao.mockRejectedValueOnce(new Error('caiu'));
    wrapper = mountGuide();
    await flushPromises();

    await findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CONFIRM').trigger(
      'click'
    );
    await flushPromises();

    const cartao = wrapper.get('[data-cartao-acao]');
    expect(cartao.find('[data-conferindo]').exists()).toBe(true);
    expect(cartao.findAll('button')).toHaveLength(0);
    expect(cartao.text()).not.toContain('AUTONOMIA_GUIDE.ACTION_CARD.TITLE');
    expect(cartao.find('[data-sem-desfazer]').exists()).toBe(false);
  });

  // Sem tela que abra para ela, o botão pergunta de novo ao servidor.
  it('sem certeza e sem tela, o botão confere de novo', async () => {
    comAcaoProposta();
    AutonomiaGuideAPI.executarAcao
      .mockRejectedValueOnce({
        response: { status: 409, data: { acao_estado: 'sem_certeza' } },
      })
      .mockResolvedValueOnce({ data: { mensagem: 'Pronto, feito.' } });
    wrapper = mountGuide();
    await flushPromises();

    await findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CONFIRM').trigger(
      'click'
    );
    await flushPromises();
    expect(wrapper.get('[data-cartao-acao]').text()).toContain(
      'AUTONOMIA_GUIDE.ACTION.NOT_SURE_CHECK'
    );
    await findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CHECK_AGAIN').trigger(
      'click'
    );
    await flushPromises();

    expect(wrapper.get('[data-cartao-acao]').text()).toContain(
      'Pronto, feito.'
    );
  });

  // #2889: feita em outra aba também mudou o registro; quem embute relê.
  it('tells the host screen when the action was already done in another tab', async () => {
    comAcaoProposta();
    AutonomiaGuideAPI.executarAcao.mockRejectedValue({
      response: {
        status: 409,
        data: { acao_estado: 'feita', mensagem: 'Pronto, feito.' },
      },
    });
    wrapper = mountGuide();
    await flushPromises();

    await findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CONFIRM').trigger(
      'click'
    );
    await flushPromises();

    expect(wrapper.emitted('acaoConfirmada')).toEqual([[ACAO.nome]]);
  });

  // Revisão da #861: a conversa aberta foi apagada (em outra aba ou pelo próprio
  // Guia). A pergunta abre uma conversa nova em vez de falhar.
  it('starts a new conversation when the open one no longer exists', async () => {
    const store = useAutonomiaGuideStore();
    store.definirConversa(12);
    AutonomiaGuideAPI.chat
      .mockRejectedValueOnce({ response: { status: 404 } })
      .mockResolvedValueOnce({
        data: { id: 'pedido-2', status: 'pending', conversa_id: 13 },
      });
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: { status: 'done', available: true, text: 'Assim.' },
    });
    wrapper = mountGuide();
    await flushPromises();

    await perguntar(wrapper, 'Como crio um funil?');
    await esperarUmaBusca();
    await flushPromises();

    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledTimes(2);
    expect(AutonomiaGuideAPI.chat.mock.calls[0][0].conversaId).toBe(12);
    expect(AutonomiaGuideAPI.chat.mock.calls[1][0].conversaId).toBeNull();
    expect(store.conversaAtual()).toBe(13);
    expect(useAlert).not.toHaveBeenCalled();
  });

  // Sem conversa na tela, um 404 é o Guia fora do ar para a conta: não repete.
  it('does not retry a 404 when no conversation was open', async () => {
    AutonomiaGuideAPI.chat.mockRejectedValue({ response: { status: 404 } });
    wrapper = mountGuide();
    await flushPromises();

    await perguntar(wrapper, 'Como crio um funil?');

    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledOnce();
  });

  it('lets the user confirm again after declining', async () => {
    comAcaoProposta();
    AutonomiaGuideAPI.executarAcao.mockReturnValue(new Promise(() => {}));
    wrapper = mountGuide();
    await flushPromises();

    await findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CANCEL').trigger(
      'click'
    );
    await flushPromises();
    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.ACTION.CANCELLED');
    // #4085 — já foi respondida: não pergunta de novo.
    expect(wrapper.text()).not.toContain('AUTONOMIA_GUIDE.ACTION_CARD.TITLE');
    expect(wrapper.get('[data-sem-desfazer]').text()).toBe(
      'AUTONOMIA_GUIDE.ACTION_CARD.NO_UNDO_AFTER_NO'
    );

    await findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CONFIRM').trigger(
      'click'
    );
    await flushPromises();

    expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledOnce();
  });

  // #4085 — duas ações sem desfazer no mesmo pedido: antes a segunda apagava a
  // primeira. A pessoa responde uma, e a próxima aparece.
  describe('mais de uma ação para confirmar', () => {
    const comDuas = () =>
      useAutonomiaGuideStore().addAssistantMessage({
        content: 'É só confirmar aqui embaixo.',
        pedidoId: 'p1',
        acao: {
          ...ACAO,
          fila: {
            posicao: 1,
            total: 2,
            proximas: [
              {
                pedido_id: 'p2',
                nome: 'apagar_etiqueta',
                dados: { id: 3 },
                descricao: { frase: 'Vou apagar a etiqueta antiga.' },
                fila: { posicao: 2, total: 2 },
              },
            ],
          },
        },
      });
    const cartoes = () => wrapper.findAll('[data-cartao-acao]');
    const posicoes = () => wrapper.findAll('[data-posicao]').length;
    const ambar = () =>
      cartoes().map(cartao => cartao.classes('border-n-amber-7'));
    const tocar = async chave => {
      await findByLabel(wrapper, chave).trigger('click');
      await flushPromises();
    };

    it('mostra uma de cada vez, e o "Não" pula só aquela', async () => {
      comDuas();
      AutonomiaGuideAPI.executarAcao.mockResolvedValue({
        data: { mensagem: 'Etiqueta apagada.' },
      });
      wrapper = mountGuide();
      await flushPromises();
      expect(cartoes()).toHaveLength(1);
      expect(posicoes()).toBe(1);

      await tocar('AUTONOMIA_GUIDE.ACTION.CANCEL');

      expect(AutonomiaGuideAPI.recusarAcao).toHaveBeenCalledWith('p1');
      expect(cartoes()).toHaveLength(2);
      expect(cartoes()[0].findAll('button')).toHaveLength(0);
      // Âmbar é só o da vez.
      expect(ambar()).toEqual([false, true]);
      expect(cartoes()[1].text()).toContain('Vou apagar a etiqueta antiga.');
      expect(wrapper.find('[data-sem-texto]').exists()).toBe(false);

      // O segundo toque de um toque duplo cai na próxima, e não vale.
      await tocar('AUTONOMIA_GUIDE.ACTION.CONFIRM');
      await tocar('AUTONOMIA_GUIDE.ACTION.CANCEL');
      expect(AutonomiaGuideAPI.executarAcao).not.toHaveBeenCalled();
      expect(AutonomiaGuideAPI.recusarAcao).toHaveBeenCalledOnce();

      const relogio = vi.spyOn(Date, 'now').mockReturnValue(Date.now() + 1000);
      await tocar('AUTONOMIA_GUIDE.ACTION.CONFIRM');
      relogio.mockRestore();

      expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledOnce();
      expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledWith({
        acao: 'apagar_etiqueta',
        dados: { id: 3 },
        pedidoId: 'p2',
      });
      expect(cartoes()[1].text()).toContain('Etiqueta apagada.');
      expect(ambar()).toEqual([false, false]);
    });

    // A pergunta repetida: a primeira já foi respondida em outra aba.
    it('as que faltam aparecem abaixo da resposta', async () => {
      const [{ pedido_id: pedidoId, ...segunda }] =
        comDuas().acao.fila.proximas;
      useAutonomiaGuideStore().reset();
      AutonomiaGuideAPI.chat.mockResolvedValue({
        data: { id: 'p1', status: 'pending', repetida: true },
      });
      AutonomiaGuideAPI.resposta.mockResolvedValue({
        data: {
          status: 'done',
          available: true,
          text: 'São duas.',
          da_fila: [
            {
              pedido_id: 'p1',
              status: 'done',
              resposta: '',
              acao: { ...ACAO, fila: { posicao: 1, total: 2 } },
              acao_estado: 'feita',
              acao_resultado: 'Pronto.',
            },
            {
              pedido_id: pedidoId,
              status: 'done',
              resposta: '',
              acao: segunda,
              acao_estado: null,
            },
          ],
        },
      });
      AutonomiaGuideAPI.executarAcao.mockResolvedValue({
        data: { mensagem: 'Etiqueta apagada.' },
      });
      wrapper = mountGuide();
      await perguntar(wrapper, 'apaga as duas');
      await esperarUmaBusca();
      await flushPromises();

      expect(
        useAutonomiaGuideStore().messages.map(item => item.message.content)
      ).toEqual(['apaga as duas', 'São duas.', '', '']);
      expect(cartoes()[0].text()).toContain('Pronto.');
      expect(ambar()).toEqual([false, true]);

      await tocar('AUTONOMIA_GUIDE.ACTION.CONFIRM');
      expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledWith({
        acao: 'apagar_etiqueta',
        dados: { id: 3 },
        pedidoId: 'p2',
      });
    });

    // #4083 — quem rolou não é puxado pela resposta. Aqui a pessoa acabou de tocar
    // no cartão: a próxima vem à vista.
    it('a pessoa rolou e tocou em "Não": a próxima vem inteira à vista', async () => {
      comDuas();
      wrapper = mountGuide();
      await flushPromises();

      const conversa = wrapper.find('[role="log"]').element;
      Object.defineProperties(conversa, {
        scrollHeight: { value: 2000 },
        clientHeight: { value: 500 },
      });
      conversa.scrollTop = 400;
      await wrapper.find('[role="log"]').trigger('wheel');
      // O cartão novo vai de 900 a 1200; a janela mostra de 400 a 900.
      const medida = vi
        .spyOn(Element.prototype, 'getBoundingClientRect')
        .mockImplementation(function medir() {
          if (this === conversa) return { top: 0, bottom: 500 };
          return {
            top: 900 - conversa.scrollTop,
            bottom: 1200 - conversa.scrollTop,
          };
        });
      await tocar('AUTONOMIA_GUIDE.ACTION.CANCEL');
      medida.mockRestore();

      expect(cartoes()).toHaveLength(2);
      expect(conversa.scrollTop).toBe(716);
    });

    // #4083 — a mensagem que não foi enviada desce para o fim. Ela não pode levar a
    // tela embora da próxima ação, nem a próxima ação esconder uma falha nova.
    it('com uma mensagem não enviada no fim, cada coisa vem à vista na sua hora', async () => {
      const store = useAutonomiaGuideStore();
      comDuas();
      wrapper = mountGuide();
      await flushPromises();

      const conversa = wrapper.find('[role="log"]').element;
      Object.defineProperties(conversa, {
        scrollHeight: { value: 2000 },
        clientHeight: { value: 500 },
      });
      const [joao, rita] = ['e avisa o João', 'e a Rita também'].map(texto =>
        store.addUserMessage(texto)
      );
      await flushPromises();
      const falhar = async ({ id }) => {
        store.marcarNaoEnviada(id);
        await flushPromises();
      };
      conversa.scrollTop = 1500;
      await falhar(joao);
      expect(conversa.scrollTop).toBe(2000);

      conversa.scrollTop = 400;
      const medida = vi
        .spyOn(Element.prototype, 'getBoundingClientRect')
        .mockImplementation(function medir() {
          if (this === conversa) return { top: 0, bottom: 500 };
          return {
            top: 900 - conversa.scrollTop,
            bottom: 1200 - conversa.scrollTop,
          };
        });
      await tocar('AUTONOMIA_GUIDE.ACTION.CANCEL');
      medida.mockRestore();
      expect(cartoes()).toHaveLength(2);
      expect(conversa.scrollTop).toBe(716);

      // Ela está lendo o cartão da vez: a falha nova desce sem tirá-la dele.
      await falhar(rita);
      expect(conversa.scrollTop).toBe(716);
      expect(wrapper.findAll('[data-nao-enviada]')).toHaveLength(2);
      expect(ambar()).toEqual([false, true]);
    });

    it('conferir a anterior não tira o destaque da ação da vez', async () => {
      comDuas();
      AutonomiaGuideAPI.executarAcao.mockRejectedValueOnce({
        response: { status: 422, data: { acao_estado: 'sem_certeza' } },
      });
      wrapper = mountGuide();
      await flushPromises();
      await tocar('AUTONOMIA_GUIDE.ACTION.CONFIRM');
      expect(ambar()).toEqual([false, true]);

      AutonomiaGuideAPI.executarAcao.mockReturnValueOnce(new Promise(() => {}));
      await tocar('AUTONOMIA_GUIDE.ACTION.CHECK_AGAIN');

      expect(cartoes()[0].find('[data-conferindo]').exists()).toBe(true);
      expect(ambar()).toEqual([false, true]);
    });

    it('sem saber recusar no servidor, a próxima aparece igual', async () => {
      comDuas();
      AutonomiaGuideAPI.recusarAcao.mockRejectedValueOnce({
        response: { status: 404 },
      });
      wrapper = mountGuide();
      await flushPromises();

      await tocar('AUTONOMIA_GUIDE.ACTION.CANCEL');

      expect(cartoes()).toHaveLength(2);
    });

    // A pessoa deixou a fila para trás, perguntou outra coisa e voltou ao cartão:
    // a campanha que entra depois dele ainda não foi respondida.
    it('a campanha a que falta algo entra no meio da conversa com o botão do conserto', async () => {
      const store = useAutonomiaGuideStore();
      const conserto = {
        falta: 'Falta escolher quem vai receber.',
        rotulo: 'Dizer quem recebe',
        pedido: 'Quais públicos?',
      };
      store.addAssistantMessage({
        content: 'São duas.',
        pedidoId: 'p1',
        acao: {
          ...ACAO,
          fila: {
            posicao: 1,
            total: 2,
            proximas: [
              {
                pedido_id: 'p2',
                nome: 'POST campaigns',
                dados: {},
                descricao: { frase: 'Mandar a campanha Natal.', conserto },
                fila: { posicao: 2, total: 2 },
              },
            ],
          },
        },
      });
      store.addUserMessage('quantos contatos tenho?');
      store.addAssistantMessage({ content: 'Você tem 12.' });
      wrapper = mountGuide();
      await flushPromises();

      await tocar('AUTONOMIA_GUIDE.ACTION.CANCEL');

      expect(cartoes()).toHaveLength(2);
      expect(ambar()).toEqual([false, true]);
      expect(findByLabel(wrapper, conserto.rotulo)).toBeTruthy();
      expect(
        findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CONFIRM')
      ).toBeFalsy();
      expect(wrapper.get('[data-sem-desfazer]').text()).toBe(conserto.falta);

      // O segundo toque de um toque duplo cai no conserto, e não vale.
      pedidoAberto();
      await tocar(conserto.rotulo);
      expect(AutonomiaGuideAPI.chat).not.toHaveBeenCalled();

      const relogio = vi.spyOn(Date, 'now').mockReturnValue(Date.now() + 1000);
      await tocar(conserto.rotulo);
      relogio.mockRestore();
      expect(AutonomiaGuideAPI.chat).toHaveBeenCalledOnce();
    });

    // Ao reabrir, o cartão da fila volta para antes da pergunta feita no meio.
    it('reaberta a conversa, o conserto continua até a pessoa tocar nele', async () => {
      const store = useAutonomiaGuideStore();
      const conserto = {
        falta: 'Falta escolher quem vai receber.',
        rotulo: 'Dizer quem recebe',
        pedido: 'Quais públicos?',
      };
      store.addAssistantMessage({
        content: '',
        pedidoId: 'p2',
        acao: {
          nome: 'POST campaigns',
          dados: { corpo: { title: 'Natal' } },
          descricao: { frase: 'Mandar a campanha Natal.', conserto },
          fila: { posicao: 2, total: 2 },
        },
      });
      store.addUserMessage('manda também a de Páscoa');
      // Outra campanha não responde a esta.
      store.addAssistantMessage({
        content: 'Confira.',
        pedidoId: 'p3',
        acao: {
          nome: 'POST campaigns',
          dados: { corpo: { title: 'Páscoa' } },
          descricao: { frase: 'Mandar a campanha Páscoa.' },
        },
      });
      pedidoAberto();
      wrapper = mountGuide();
      await flushPromises();

      await findByLabel(wrapper, conserto.rotulo).trigger('click');
      await flushPromises();

      expect(findByLabel(wrapper, conserto.rotulo)).toBeFalsy();
    });

    it('reaberta a conversa, a mesma campanha com outro nome já responde', async () => {
      const store = useAutonomiaGuideStore();
      const conserto = {
        falta: 'Falta escolher quem vai receber.',
        rotulo: 'Dizer quem recebe',
        pedido: 'Quais públicos?',
      };
      const mudar = (title, resto) => ({
        nome: 'PATCH campaigns/:id',
        dados: { caminho: { id: 42 }, corpo: { title } },
        ...resto,
      });
      store.addAssistantMessage({
        content: '',
        pedidoId: 'p2',
        acao: mudar('Natal', {
          descricao: { frase: 'Mudar a campanha Natal.', conserto },
          fila: { posicao: 2, total: 2 },
        }),
      });
      store.addUserMessage('para os clientes, e o nome é Festas');
      store.addAssistantMessage({
        content: 'Confira.',
        pedidoId: 'p3',
        acao: mudar('Festas', {
          descricao: { frase: 'Mudar a campanha Festas.' },
        }),
      });
      wrapper = mountGuide();
      await flushPromises();

      expect(findByLabel(wrapper, conserto.rotulo)).toBeFalsy();
      expect(ambar()).toEqual([false, true]);
    });

    it('uma ação só não mostra a posição', async () => {
      comAcaoProposta();
      wrapper = mountGuide();
      await flushPromises();

      expect(posicoes()).toBe(0);
    });
  });

  // #617 — o artigo que a Central de Ajuda leu ganha um segundo botão,
  // separado do "Ir para a tela": ele abre o artigo inteiro, não navega.
  it('shows a button to read the full article when the guide read one', async () => {
    comArtigoLido();
    wrapper = mountGuide();
    await flushPromises();

    expect(findByLabel(wrapper, 'AUTONOMIA_GUIDE.READ_ARTICLE')).toBeTruthy();
  });

  it('does not show the article button when the guide read no article', async () => {
    const store = useAutonomiaGuideStore();
    store.addAssistantMessage({ content: 'Oi, tudo bem?' });
    wrapper = mountGuide();
    await flushPromises();

    expect(findByLabel(wrapper, 'AUTONOMIA_GUIDE.READ_ARTICLE')).toBeFalsy();
  });

  it('navigates to the full article, scoped to the account, on click', async () => {
    comArtigoLido();
    wrapper = mountGuide();
    await flushPromises();

    await findByLabel(wrapper, 'AUTONOMIA_GUIDE.READ_ARTICLE').trigger('click');

    expect(routerPush).toHaveBeenCalledWith({
      name: 'central_de_ajuda_artigo',
      params: { accountId: 1, ref: '02-04' },
    });
  });

  // #4084 (3.1) — no celular o Guia cobre a tela: todo botão que leva a outro
  // lugar mostra o lugar, inclusive artigo e conversa.
  describe('sair do Guia', () => {
    const larguraDaJanela = window.innerWidth;
    const tela = largura => {
      window.innerWidth = largura;
      window.dispatchEvent(new Event('resize'));
    };
    const navegou = (para = {}, falha = undefined, de = {}) =>
      aoNavegar.forEach(ouvir =>
        ouvir({ query: {}, ...para }, { query: {}, ...de }, falha)
      );
    beforeEach(() => fecharGuia.mockClear());
    afterEach(() => tela(larguraDaJanela));

    it('no celular, qualquer navegação tira o Guia da frente', async () => {
      tela(390);
      wrapper = mountGuide();
      await flushPromises();

      navegou();
      expect(fecharGuia).toHaveBeenCalledTimes(1);
      // Já estava na tela: ela também tem que aparecer.
      navegou({}, { type: 16 });
      expect(fecharGuia).toHaveBeenCalledTimes(2);
    });

    it('fica quando a navegação foi impedida ou é o link que abre o Guia', async () => {
      tela(390);
      wrapper = mountGuide();
      await flushPromises();

      navegou({}, { type: 4 });
      navegou({ query: { guia: 'aviso' } });
      navegou({}, undefined, { query: { guia: 'aviso' } });
      expect(fecharGuia).not.toHaveBeenCalled();
    });

    it('no computador ele fica ao lado, com o passo a passo', async () => {
      tela(1280);
      wrapper = mountGuide();
      await flushPromises();

      navegou();
      expect(fecharGuia).not.toHaveBeenCalled();
    });
  });

  // A pergunta "como eu faço X" pode trazer artigo junto com a resposta; a
  // tela precisa guardar isso no registro, do mesmo jeito que já guarda
  // `navigation` e `acao`. Aqui o backend só manda o campo SINGULAR antigo
  // (sem `artigos`) — o caso de uma instância do deploy blue/green que ainda
  // não subiu a mudança da #636 — e a tela não pode perder o artigo por isso.
  it('carries the article the guide read into the thread, even from the old singular field', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: {
        status: 'done',
        available: true,
        text: 'É em Configurações > Canais.',
        artigo: ARTIGO,
      },
    });
    wrapper = mountGuide();

    await perguntar(wrapper, 'como conecto o whatsapp?');
    await esperarUmaBusca();
    await flushPromises();

    expect(useAutonomiaGuideStore().messages[1].artigos).toEqual([ARTIGO]);
  });

  // #636 — pergunta com várias partes ganha um botão "Ir para" por tela e um
  // link "Ler" por artigo, em duas seções separadas. Rotas reais do registro
  // do Guia, sem parâmetro, para não depender de `useLevarAteLa` resolver id.
  const TELA_A = {
    route_name: 'labels_list',
    params: {},
    highlight: null,
    rotulo: 'Etiquetas',
  };
  const TELA_B = {
    route_name: 'settings_inbox_new',
    params: {},
    highlight: null,
    rotulo: 'Nova caixa',
  };
  const TELA_C = {
    route_name: 'first_steps',
    params: {},
    highlight: null,
    rotulo: 'Primeiros passos',
  };
  const ARTIGO_B = { ref: '02-05', titulo: 'Conectar o Instagram' };
  // O modelo não mandou `rotulo` nesta: o botão cai no numerado, não no genérico repetido.
  const TELA_SEM_ROTULO = {
    route_name: 'settings_inbox_new',
    params: {},
    highlight: null,
    rotulo: null,
  };

  it('shows one "Ir para" button per screen and one "Ler" link per article, with more than one of each', async () => {
    const store = useAutonomiaGuideStore();
    store.addAssistantMessage({
      content: 'Aqui estão os passos.',
      navigations: [TELA_A, TELA_B, TELA_C],
      artigos: [ARTIGO, ARTIGO_B],
    });
    wrapper = mountGuide();
    await flushPromises();

    // Revisão #637 do PR: sem título de seção para os botões de tela — o texto de
    // cada botão já diz "Ir para", repetir isso acima deles seria redundante.
    expect(wrapper.text()).not.toContain('AUTONOMIA_GUIDE.GO_TO_SECTION');
    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.READ_SECTION');
    const irPara = wrapper
      .findAll('button')
      .filter(b => b.text().includes('AUTONOMIA_GUIDE.GO_TO_SCREEN_NAMED'));
    const ler = wrapper
      .findAll('button')
      .filter(b => b.text().includes('AUTONOMIA_GUIDE.READ_ARTICLE_NAMED'));

    expect(irPara).toHaveLength(3);
    expect(ler).toHaveLength(2);
  });

  it('looks just like before with a single screen and a single article', async () => {
    const store = useAutonomiaGuideStore();
    store.addAssistantMessage({
      content: 'Aqui está.',
      navigations: [TELA_A],
      artigos: [ARTIGO],
    });
    wrapper = mountGuide();
    await flushPromises();

    expect(wrapper.text()).not.toContain('AUTONOMIA_GUIDE.READ_SECTION');
    expect(findByLabel(wrapper, 'AUTONOMIA_GUIDE.GO_TO_SCREEN')).toBeTruthy();
    expect(findByLabel(wrapper, 'AUTONOMIA_GUIDE.READ_ARTICLE')).toBeTruthy();
  });

  // Backend antigo (deploy blue/green, #636): manda só o campo singular
  // `navigation`, sem `navigations`. O store embrulha, e o botão tem que
  // aparecer do mesmo jeito.
  it('turns an old-shape response with only the singular `navigation` field into a button', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: {
        status: 'done',
        available: true,
        text: 'É em Configurações > Etiquetas.',
        navigation: TELA_A,
      },
    });
    wrapper = mountGuide();

    await perguntar(wrapper, 'onde ficam as etiquetas?');
    await esperarUmaBusca();
    await flushPromises();

    expect(findByLabel(wrapper, 'AUTONOMIA_GUIDE.GO_TO_SCREEN')).toBeTruthy();
  });

  // Revisão #637 do PR: o rótulo chega no botão de verdade, interpolado — não
  // só a chave de tradução. Sem rótulo (TELA_B), o botão fica numerado pela
  // posição entre as telas VÁLIDAS, não pela posição na lista original.
  it('shows the screen label on the "Ir para" button, interpolated, and numbers the ones without a label', async () => {
    const store = useAutonomiaGuideStore();
    store.addAssistantMessage({
      content: 'Aqui.',
      navigations: [TELA_A, TELA_SEM_ROTULO],
    });
    wrapper = mountGuide({ t: tComInterpolacao });
    await flushPromises();

    expect(findByLabel(wrapper, 'Ir para: Etiquetas')).toBeTruthy();
    expect(findByLabel(wrapper, 'Ir para a tela 2')).toBeTruthy();
  });

  // #4083 — o servidor não confirmou uma ação: o botão diz o que a pessoa vai ver.
  it.each([
    ['sozinha', [], ['Ver a conversa com Rita']],
    [
      'com outra tela',
      ['TELA_A'],
      ['Ver a conversa com Rita', 'Ir para: Etiquetas'],
    ],
  ])('uses the server button text as is (%s)', async (_, outras, botoes) => {
    const store = useAutonomiaGuideStore();
    store.addAssistantMessage({
      content: 'Não deu para confirmar.',
      navigations: [
        { ...TELA_B, botao: 'Ver a conversa com Rita' },
        ...outras.map(() => TELA_A),
      ],
    });
    wrapper = mountGuide({ t: tComInterpolacao });
    await flushPromises();

    botoes.forEach(texto => expect(findByLabel(wrapper, texto)).toBeTruthy());
  });

  // #4083 — com o card de um cliente aberto ao lado, a pessoa ainda vai ver o do outro. Num formulário no meio da tela,
  // nenhum botão a leva embora.
  it.each([
    ['uma gaveta', '<div role="dialog" aria-modal="true"></div>', true],
    ['um formulário', '<dialog open></dialog>', false],
  ])('com %s ao lado, o botão de conferir', async (_, janela, fica) => {
    const larguraDaJanela = window.innerWidth;
    window.innerWidth = 1440;
    window.dispatchEvent(new Event('resize'));
    const medir = vi
      .spyOn(Element.prototype, 'getClientRects')
      .mockReturnValue([{}]);
    const aoLado = document.createElement('div');
    aoLado.innerHTML = janela;
    document.body.appendChild(aoLado);
    const observar = mount({
      setup: () => {
        useObservarJanelas(ref(true));
        return () => null;
      },
    });
    useAutonomiaGuideStore().addAssistantMessage({
      content: 'Toque abaixo para ver.',
      navigations: [{ ...TELA_B, botao: 'Ver o card de Rita' }, TELA_A],
    });
    wrapper = mountGuide({ t: tComInterpolacao });
    await flushPromises();

    const aVista = texto =>
      findByLabel(wrapper, texto).element.style.display !== 'none' &&
      findByLabel(wrapper, texto).element.parentElement.style.display !==
        'none';
    expect(aVista('Ver o card de Rita')).toBe(fica);
    expect(aVista('Ir para: Etiquetas')).toBe(false);

    observar.unmount();
    aoLado.remove();
    medir.mockRestore();
    window.innerWidth = larguraDaJanela;
    window.dispatchEvent(new Event('resize'));
  });

  // Exercita o filtro de `telasValidas`: uma rota que o roteador recusa (fora
  // do registro do Guia) não vira botão nem quebra as outras.
  it('drops a screen the router refuses to resolve, keeping the valid ones', async () => {
    const recusada = {
      route_name: 'rota_que_nao_existe_no_guia',
      params: {},
      highlight: null,
      rotulo: 'Fantasma',
    };
    const store = useAutonomiaGuideStore();
    store.addAssistantMessage({
      content: 'Aqui.',
      navigations: [TELA_A, recusada],
    });
    wrapper = mountGuide();
    await flushPromises();

    expect(findByLabel(wrapper, 'AUTONOMIA_GUIDE.GO_TO_SCREEN')).toBeTruthy();
    expect(wrapper.text()).not.toContain('Fantasma');
  });

  it('navigates to the screen behind the clicked "Ir para" button', async () => {
    const store = useAutonomiaGuideStore();
    store.addAssistantMessage({
      content: 'Aqui.',
      navigations: [TELA_A, TELA_B],
    });
    wrapper = mountGuide();
    await flushPromises();

    const botoes = wrapper
      .findAll('button')
      .filter(b => b.text().includes('AUTONOMIA_GUIDE.GO_TO_SCREEN_NAMED'));
    await botoes[1].trigger('click');

    expect(routerPush).toHaveBeenCalledWith({
      name: 'settings_inbox_new',
      params: {},
    });
  });

  // #933 — o que o Guia anotou no turno aparece sob a resposta, e Esquecer apaga.
  it('shows what the guide noted under the answer, and forgetting removes it', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: {
        status: 'done',
        available: true,
        text: 'Anotei.',
        lembrancas: [{ id: 7, texto: 'Fala curto', de_quem: 'minha' }],
      },
    });
    wrapper = mountGuide();

    await perguntar(wrapper, 'fala curto comigo');
    await esperarUmaBusca();
    await flushPromises();

    expect(wrapper.find('[data-anotei]').text()).toContain(
      'AUTONOMIA_GUIDE.MEMORY.NOTED'
    );
    await findByLabel(wrapper, 'AUTONOMIA_GUIDE.MEMORY.FORGET').trigger(
      'click'
    );
    await flushPromises();

    expect(AutonomiaGuideAPI.apagarMemoria).toHaveBeenCalledWith(7);
    expect(wrapper.find('[data-anotei]').exists()).toBe(false);
  });

  // #4082 — "o que você sabe da minha empresa?": a lista vem embaixo da resposta.
  describe('a lista do que o Guia anotou, na resposta', () => {
    const cidade = {
      id: 9,
      chave: 'cidade',
      texto: 'Campinas',
      fonte: 'cnpj',
    };
    const pergunta = async (texto, anotacoes) => {
      pedidoAberto();
      AutonomiaGuideAPI.resposta.mockResolvedValue({
        data: { status: 'done', available: true, text: 'Isto.', anotacoes },
      });
      await perguntar(wrapper, texto);
      await esperarUmaBusca();
      await flushPromises();
    };
    const listas = () =>
      wrapper
        .findAll('[data-lista-anotada]')
        .map(lista =>
          lista
            .findAll('[data-secao]')
            .map(secao => secao.attributes('data-secao'))
        );

    beforeEach(() => {
      AutonomiaGuideAPI.memorias.mockResolvedValue({
        data: {
          pessoais: [{ id: 3, texto: 'Fala curto' }],
          corretora: [cidade],
          pode_editar_corretora: true,
        },
      });
      wrapper = mountGuide();
    });

    it('aparece quando a resposta pede, e só nela', async () => {
      await pergunta('oi', null);
      expect(listas()).toEqual([]);

      await pergunta('o que você sabe da minha empresa?', 'empresa');
      expect(listas()).toEqual([['corretora']]);
      expect(wrapper.find('[data-lista-anotada]').text()).toContain('Campinas');
    });

    it('cada parte aparece uma vez só, na resposta mais nova', async () => {
      await pergunta('o que você lembra?', 'tudo');
      await pergunta('e de mim?', 'pessoa');
      expect(listas()).toEqual([['corretora'], ['pessoais']]);

      await pergunta('e da empresa?', 'empresa');
      expect(listas()).toEqual([['pessoais'], ['corretora']]);
    });

    it('ela corrigiu pela conversa: a lista de cima acompanha', async () => {
      await pergunta('o que você sabe da minha empresa?', 'empresa');
      AutonomiaGuideAPI.memorias.mockResolvedValue({
        data: { corretora: [{ ...cidade, texto: 'Santos' }] },
      });

      await pergunta('a cidade é Santos', null);
      await vi.advanceTimersByTimeAsync(500);
      await flushPromises();
      expect(wrapper.find('[data-lista-anotada]').text()).toContain('Santos');
    });

    it('perguntou de novo: a correção aberta e o Desfazer vão para a lista nova', async () => {
      await pergunta('o que você lembra?', 'tudo');
      const naLista = seletor =>
        wrapper.findAll('[data-lista-anotada]').at(-1).find(seletor);
      AutonomiaGuideAPI.apagarMemoria.mockResolvedValue({
        data: { token: 'volta' },
      });
      await naLista('[data-memoria="3"] [data-apaga-ou-volta]').trigger(
        'click'
      );
      await flushPromises();
      await naLista('[data-memoria="9"] button').trigger('click');
      await flushPromises();
      await naLista('[data-memoria="9"] textarea').setValue('Santos');

      await pergunta('e da empresa?', 'empresa');
      expect(listas()).toEqual([['pessoais'], ['corretora']]);
      const campo = naLista('[data-memoria="9"] textarea').element;
      expect(campo.value).toBe('Santos');
      expect(document.activeElement).not.toBe(campo);

      await pergunta('e de mim?', 'pessoa');
      expect(naLista('[data-memoria="3"]').text()).toContain(
        'AUTONOMIA_GUIDE.MEMORY.UNDO'
      );
    });

    it('duas partes na tela: uma busca só, e a que chega atrasada não apaga o Desfazer', async () => {
      await pergunta('o que você lembra?', 'tudo');
      const antes = AutonomiaGuideAPI.memorias.mock.calls.length;
      let atrasada;
      AutonomiaGuideAPI.memorias.mockReturnValueOnce(
        new Promise(resolve => {
          atrasada = resolve;
        })
      );
      emitter.emit(BUS_EVENTS.GUIDE_MEMORIA_UPDATED);
      await vi.advanceTimersByTimeAsync(500);
      expect(AutonomiaGuideAPI.memorias.mock.calls.length).toBe(antes + 1);

      await pergunta('e agora?', 'tudo');
      AutonomiaGuideAPI.apagarMemoria.mockResolvedValue({
        data: { token: 'volta' },
      });
      await wrapper
        .find('[data-memoria="3"] [data-apaga-ou-volta]')
        .trigger('click');
      await flushPromises();
      atrasada({ data: { pessoais: [{ id: 3, texto: 'Fala curto' }] } });
      await flushPromises();

      expect(wrapper.find('[data-memoria="3"]').text()).toContain(
        'AUTONOMIA_GUIDE.MEMORY.UNDO'
      );
    });

    const abrirCorrecao = async (raiz, texto) => {
      await raiz.find('[data-memoria="9"] button').trigger('click');
      await flushPromises();
      await raiz.find('[data-memoria="9"] textarea').setValue(texto);
    };

    it('a tela inteira continua a correção que ela começou na resposta', async () => {
      await pergunta('o que você sabe da minha empresa?', 'empresa');
      await abrirCorrecao(wrapper.find('[data-lista-anotada]'), 'Santos');

      const cabecalho = wrapper.findComponent({ name: 'GuideHeader' }).vm;
      cabecalho.$emit('memoria');
      await flushPromises();
      expect(wrapper.find('[data-memoria="9"] textarea').element.value).toBe(
        'Santos'
      );

      AutonomiaGuideAPI.corrigirMemoria.mockResolvedValue({
        data: { ...cidade, texto: 'Curitiba', fonte: 'pessoa' },
      });
      await wrapper.find('[data-memoria="9"] textarea').setValue('Curitiba');
      await wrapper.find('[data-memoria="9"] form').trigger('submit');
      await flushPromises();
      cabecalho.$emit('memoria');
      await flushPromises();
      const naResposta = wrapper.find('[data-lista-anotada]');
      expect(naResposta.find('form').exists()).toBe(false);
      expect(naResposta.text()).not.toContain('Santos');
    });

    it('a conversa apagada em outra aba não leva a correção aberta', async () => {
      await pergunta('o que você sabe da minha empresa?', 'empresa');
      await abrirCorrecao(wrapper.find('[data-lista-anotada]'), 'Santos');

      useAutonomiaGuideStore().definirConversa(null);
      await flushPromises();
      useAutonomiaGuideStore().definirConversa(77);
      await flushPromises();
      await pergunta('e da empresa?', 'empresa');

      const campo = wrapper.find('[data-lista-anotada] textarea').element;
      expect(campo.value).toBe('Santos');
    });

    it('outra conversa começa com a lista dela', async () => {
      await pergunta('o que você sabe da minha empresa?', 'empresa');
      await abrirCorrecao(wrapper.find('[data-lista-anotada]'), 'Santos');

      wrapper.findComponent({ name: 'GuideHeader' }).vm.$emit('reset');
      await flushPromises();
      await pergunta('o que você sabe da minha empresa?', 'empresa');
      expect(wrapper.find('[data-lista-anotada] form').exists()).toBe(false);
    });

    it('com uma ação esperando no fim, a lista que chega deixa os botões à vista', async () => {
      wrapper.unmount();
      const turno = {
        status: 'done',
        resposta: 'Isto.',
        navegacoes: [],
        artigos: [],
      };
      AutonomiaGuideAPI.conversaAtual.mockResolvedValue({
        data: {
          id: 5,
          turnos: [
            { ...turno, pedido_id: 'p1', pergunta: 'a', anotacoes: 'empresa' },
            {
              ...turno,
              pedido_id: 'p2',
              pergunta: 'b',
              acao: ACAO,
            },
          ],
        },
      });
      let chegar;
      AutonomiaGuideAPI.memorias.mockReturnValue(
        new Promise(resolve => {
          chegar = resolve;
        })
      );
      wrapper = mountGuide();
      await flushPromises();
      const conversa = wrapper.find('[role="log"]').element;
      Object.defineProperties(conversa, {
        scrollHeight: { value: 5000 },
        clientHeight: { value: 500 },
      });
      conversa.scrollTop = 0;
      chegar({ data: { corretora: [cidade] } });
      await flushPromises();
      expect(conversa.scrollTop).toBe(5000);
    });

    it('volta na conversa reaberta', async () => {
      wrapper.unmount();
      AutonomiaGuideAPI.conversaAtual.mockResolvedValue({
        data: {
          id: 5,
          turnos: [
            {
              pedido_id: 'p1',
              pergunta: 'o que você sabe da minha empresa?',
              status: 'done',
              resposta: 'Isto.',
              navegacoes: [],
              artigos: [],
              anotacoes: 'empresa',
            },
            {
              pedido_id: 'p2',
              pergunta: 'e de mim?',
              status: 'done',
              resposta: 'Isto.',
              navegacoes: [],
              artigos: [],
              anotacoes: 'pessoa',
            },
          ],
        },
      });
      AutonomiaGuideAPI.memorias.mockClear();
      wrapper = mountGuide();
      await flushPromises();
      await flushPromises();

      expect(listas()).toEqual([['corretora'], ['pessoais']]);
      expect(AutonomiaGuideAPI.memorias).toHaveBeenCalledTimes(1);
    });
  });

  // #3158 — o gráfico do relatório entra na resposta no lugar do marcador, e
  // aparece também na resposta retida: o número veio da ferramenta.
  describe('gráfico do relatório', () => {
    const GRAFICO = {
      id: '1',
      modo: 'ranking',
      titulo: 'Conversas resolvidas por pessoa',
      medida: 'Conversas resolvidas',
      de: '2026-10-01',
      ate: '2026-10-31',
      barras: [{ rotulo: 'Ana Souza', valor: 128 }],
    };

    const montarComGrafico = () =>
      mount(AutonomiaGuideContainer, {
        attachTo: document.body,
        global: {
          mocks: { $t: key => key },
          directives: {
            onClickOutside: {},
            onClickaway: {},
            dompurifyHtml: {},
          },
          stubs: {
            GuideGrafico: {
              name: 'GuideGrafico',
              props: ['titulo'],
              template: '<figure data-grafico>{{ titulo }}</figure>',
            },
          },
        },
      });

    const responder = async data => {
      pedidoAberto();
      AutonomiaGuideAPI.resposta.mockResolvedValue({ data });
      wrapper = montarComGrafico();
      await perguntar(wrapper, 'quem resolveu mais em outubro?');
      await esperarUmaBusca();
      await flushPromises();
    };

    it('desenha o gráfico que veio com a resposta', async () => {
      await responder({
        status: 'done',
        available: true,
        text: 'A Ana resolveu mais. [grafico:1]',
        graficos: [GRAFICO],
      });

      expect(wrapper.find('[data-grafico]').text()).toBe(
        'Conversas resolvidas por pessoa'
      );
      expect(useAutonomiaGuideStore().messages.at(-1).graficos).toEqual([
        GRAFICO,
      ]);
    });

    it('mostra o gráfico também quando a resposta foi retida', async () => {
      await responder({
        status: 'done',
        available: true,
        retido: true,
        text: null,
        graficos: [GRAFICO],
      });

      expect(wrapper.find('[data-grafico]').exists()).toBe(true);
    });
  });

  it('opens "What I know" from the header in place of the conversation', async () => {
    wrapper = mountGuide();
    await flushPromises();

    // #3184 — "O que eu sei" fica no menu "Mais", com nome escrito.
    await wrapper.find('[data-mais]').trigger('click');
    await wrapper
      .findAll('button')
      .find(botao => botao.text().includes('AUTONOMIA_GUIDE.MEMORY.TITLE'))
      .trigger('click');
    await flushPromises();

    expect(AutonomiaGuideAPI.memorias).toHaveBeenCalled();
    expect(wrapper.find('[data-secao="pessoais"]').exists()).toBe(true);
    expect(wrapper.find('[role="log"]').isVisible()).toBe(false);
    // #4085 — sem isto, o texto só para leitor de tela estica a página inteira.
    const areas = wrapper.findAll('.overflow-y-auto.flex-1');
    expect(areas.length).toBe(2);
    areas.forEach(area => expect(area.classes()).toContain('relative'));
  });

  // #944 — o link do push e do e-mail do aviso urgente abre o Guia.
  it('opens the panel from the alert link and drops the parameter from the address', async () => {
    rotaAtual.query = { guia: 'aviso', outro: '1' };
    try {
      mockPainel.value = false;
      wrapper = mountGuide();
      await flushPromises();

      expect(abrirGuia).toHaveBeenCalledTimes(1);
      expect(routerReplace).toHaveBeenCalledWith({ query: { outro: '1' } });
    } finally {
      mockPainel.value = true;
      delete rotaAtual.query;
    }
  });

  it('does not touch the panel without the alert link', async () => {
    wrapper = mountGuide();
    await flushPromises();

    expect(abrirGuia).not.toHaveBeenCalled();
    expect(routerReplace).not.toHaveBeenCalled();
  });

  it('names the panel and the message region for screen readers', async () => {
    wrapper = mountGuide();
    await flushPromises();

    expect(
      wrapper.find('[role="complementary"]').attributes('aria-label')
    ).toBe('AUTONOMIA_GUIDE.A11Y.PANEL');
    const log = wrapper.find('[role="log"]');
    expect(log.attributes('aria-live')).toBe('polite');
    expect(log.attributes('aria-label')).toBe('AUTONOMIA_GUIDE.A11Y.LOG');
    expect(
      wrapper.find('[aria-label="AUTONOMIA_GUIDE.A11Y.SEND"]').exists()
    ).toBe(true);
    expect(
      wrapper.find('[aria-label="AUTONOMIA_GUIDE.A11Y.CLOSE"]').exists()
    ).toBe(true);
  });
});

describe('motivoUtilizavel', () => {
  it('returns the reason when it reads as a message to a person', () => {
    expect(motivoUtilizavel('  Este funil não existe mais. ')).toBe(
      'Este funil não existe mais.'
    );
  });

  it('drops a reason that carries an HTTP status code', () => {
    expect(motivoUtilizavel('A plataforma respondeu 422.')).toBe('');
    expect(motivoUtilizavel('500 Internal Server Error')).toBe('');
  });

  it('keeps a number that is not an HTTP status', () => {
    expect(motivoUtilizavel('O limite é de 50 por dia.')).toBe(
      'O limite é de 50 por dia.'
    );
    expect(motivoUtilizavel('O contato 1042 já saiu do funil.')).toBe(
      'O contato 1042 já saiu do funil.'
    );
  });

  it('drops what is not a usable string', () => {
    expect(motivoUtilizavel(undefined)).toBe('');
    expect(motivoUtilizavel('   ')).toBe('');
    expect(motivoUtilizavel('x'.repeat(200))).toBe('');
  });
});

describe('AutonomiaGuideContainer — sugestões da tela aberta (#697)', () => {
  let wrapper;

  const centralCom = artigos =>
    CentralDeAjudaAPI.get.mockResolvedValueOnce({
      data: { capitulos: [{ id: '09', titulo: 'Contatos', artigos }] },
    });
  const textosDasSugestoes = w =>
    w.findAll('[data-sugestao]').map(botao => botao.text());

  afterEach(() => {
    wrapper?.unmount();
    useAutonomiaGuideStore().reset();
    vi.clearAllMocks();
    rotaAtual.name = 'home';
  });

  it('mostra os artigos da Central sobre a tela aberta, no máximo 3', async () => {
    rotaAtual.name = 'companies_dashboard_index';
    centralCom([
      {
        ref: '09-09',
        titulo: 'Empresas: cadastro',
        rota: 'companies_dashboard_index',
      },
      { ref: '09-01', titulo: 'Contatos', rota: 'contacts_dashboard_index' },
      {
        ref: '09-10',
        titulo: 'Vincular contato',
        rota: 'companies_dashboard_index',
      },
      {
        ref: '09-11',
        titulo: 'Editar empresa',
        rota: 'companies_dashboard_index',
      },
      {
        ref: '09-12',
        titulo: 'Excluir empresa',
        rota: 'companies_dashboard_index',
      },
    ]);
    wrapper = mountGuide();
    await flushPromises();

    expect(textosDasSugestoes(wrapper)).toEqual([
      'Empresas: cadastro',
      'Vincular contato',
      'Editar empresa',
    ]);
    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.SUGGESTIONS_THIS_SCREEN');
  });

  it('sem artigo da tela, mantém as sugestões gerais', async () => {
    rotaAtual.name = 'home';
    centralCom([
      { ref: '09-01', titulo: 'Contatos', rota: 'contacts_dashboard_index' },
    ]);
    wrapper = mountGuide();
    await flushPromises();

    expect(textosDasSugestoes(wrapper)).toEqual([
      'AUTONOMIA_GUIDE.SUGGESTIONS.KANBAN',
      'AUTONOMIA_GUIDE.SUGGESTIONS.WHATSAPP',
      'AUTONOMIA_GUIDE.SUGGESTIONS.REPORTS',
    ]);
  });

  it('se a Central não responde, mantém as sugestões gerais', async () => {
    rotaAtual.name = 'companies_dashboard_index';
    CentralDeAjudaAPI.get.mockRejectedValueOnce(new Error('rede'));
    wrapper = mountGuide();
    await flushPromises();

    expect(textosDasSugestoes(wrapper)).toHaveLength(3);
    expect(textosDasSugestoes(wrapper)[0]).toBe(
      'AUTONOMIA_GUIDE.SUGGESTIONS.KANBAN'
    );
  });
});

// #895 — voz e anexos no jeito do WhatsApp.
describe('AutonomiaGuideContainer — voz e anexos', () => {
  let wrapper;

  beforeEach(() => {
    vi.useFakeTimers();
    URL.createObjectURL = vi.fn(() => 'blob:local');
    URL.revokeObjectURL = vi.fn();
  });

  afterEach(() => {
    wrapper?.unmount();
    useAutonomiaGuideStore().reset();
    vi.clearAllMocks();
    vi.useRealTimers();
  });

  const composer = () => wrapper.findComponent({ name: 'GuideComposer' });
  const audio = new Blob(['ogg'], { type: 'audio/ogg' });

  it('a mensagem de voz entra como áudio, vira texto e só então o Guia é chamado', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.transcrever.mockResolvedValue({
      data: { texto: 'quantos leads eu tenho' },
    });
    wrapper = mountGuide();

    expect(composer().props('onEnviarVoz')({ audio, duracao: 4 })).toBe(true);
    await flushPromises();

    expect(AutonomiaGuideAPI.transcrever).toHaveBeenCalledWith(audio);
    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledWith(
      expect.objectContaining({
        message: 'quantos leads eu tenho',
        history: [{ role: 'user', content: 'quantos leads eu tenho' }],
      })
    );
    const balao = wrapper.findComponent({ name: 'GuideUserMessage' });
    expect(balao.findComponent({ name: 'GuideVoz' }).props('src')).toBe(
      'blob:local'
    );
    expect(balao.text()).toContain('quantos leads eu tenho');
  });

  // #4197 — "mova esses" falado: vale o que estava na tela quando a pessoa mandou o áudio.
  it('a pessoa muda de tela enquanto o áudio vira texto: vai a tela de quando ela falou', async () => {
    pedidoAberto();
    let transcrito;
    AutonomiaGuideAPI.transcrever.mockReturnValue(
      new Promise(pronto => {
        transcrito = pronto;
      })
    );
    const antes = rotaAtual.name;
    rotaAtual.name = 'crm_kanban_index';
    wrapper = mountGuide();
    composer().props('onEnviarVoz')({ audio, duracao: 4 });
    rotaAtual.name = 'agent_list';
    transcrito({ data: { texto: 'mova esses' } });
    await flushPromises();
    rotaAtual.name = antes;

    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledWith(
      expect.objectContaining({
        message: 'mova esses',
        routeContext: 'crm_kanban_index',
      })
    );
  });

  it('o áudio que esperou o Guia terminar leva a tela do toque de enviar', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.transcrever.mockResolvedValue({
      data: { texto: 'mova esses' },
    });
    const antes = rotaAtual.name;
    rotaAtual.name = 'crm_kanban_index';
    wrapper = mountGuide();
    composer().vm.$emit('gravando', true);
    composer().vm.$emit('falou');
    rotaAtual.name = 'agent_list';
    composer().props('onEnviarVoz')({ audio, duracao: 4 });
    composer().vm.$emit('gravando', false);
    await flushPromises();
    rotaAtual.name = antes;

    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledWith(
      expect.objectContaining({ routeContext: 'crm_kanban_index' })
    );
  });

  it('a tela tirada enquanto o áudio esperava não vai com ele', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.transcrever.mockResolvedValue({
      data: { texto: 'mova esses' },
    });
    wrapper = mountGuide();
    composer().vm.$emit('gravando', true);
    composer().vm.$emit('falou');
    wrapper.findComponent({ name: 'GuideEtiquetaTela' }).vm.$emit('remover');
    composer().props('onEnviarVoz')({ audio, duracao: 4 });
    composer().vm.$emit('gravando', false);
    await flushPromises();

    const [enviado] = AutonomiaGuideAPI.chat.mock.lastCall;
    expect(enviado.routeContext).toBe(rotaAtual.name);
    expect(enviado.tela).toBeUndefined();
  });

  it('o áudio apagado não deixa a tela dele para o próximo', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.transcrever.mockResolvedValue({
      data: { texto: 'mova esses' },
    });
    const antes = rotaAtual.name;
    rotaAtual.name = 'crm_kanban_index';
    wrapper = mountGuide();
    composer().vm.$emit('gravando', true);
    composer().vm.$emit('falou');
    composer().vm.$emit('gravando', false);
    await flushPromises();
    rotaAtual.name = 'agent_list';
    composer().props('onEnviarVoz')({ audio, duracao: 4 });
    await flushPromises();
    rotaAtual.name = antes;

    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledWith(
      expect.objectContaining({ routeContext: 'agent_list' })
    );
  });

  it('transcrição que falha: erro no balão, nada pedido, e tentar de novo funciona', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.transcrever
      .mockRejectedValueOnce(new Error('rede'))
      .mockResolvedValueOnce({ data: { texto: 'cria a etiqueta urgente' } });
    wrapper = mountGuide();

    composer().props('onEnviarVoz')({ audio, duracao: 2 });
    await flushPromises();

    expect(AutonomiaGuideAPI.chat).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.VOICE.FAILED');
    expect(composer().props('isBusy')).toBe(false);

    await findByLabel(wrapper, 'AUTONOMIA_GUIDE.VOICE.RETRY').trigger('click');
    await flushPromises();

    expect(AutonomiaGuideAPI.transcrever).toHaveBeenCalledTimes(2);
    expect(AutonomiaGuideAPI.transcrever).toHaveBeenLastCalledWith(audio);
    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledWith(
      expect.objectContaining({
        message: 'cria a etiqueta urgente',
        routeContext: rotaAtual.name,
        tela: { rota: rotaAtual.name },
      })
    );
  });

  it('transcrição vazia conta como falha', async () => {
    AutonomiaGuideAPI.transcrever.mockResolvedValue({ data: { texto: '  ' } });
    wrapper = mountGuide();

    composer().props('onEnviarVoz')({ audio, duracao: 1 });
    await flushPromises();

    expect(AutonomiaGuideAPI.chat).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.VOICE.FAILED');
  });

  it('só uma foto, sem texto: o balão mostra a foto e o Guia recebe a frase padrão', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.enviarArquivo.mockResolvedValue({
      data: { signed_id: 'foto-1', nome: 'print.png' },
    });
    wrapper = mountGuide();
    const foto = new File(['png'], 'print.png', { type: 'image/png' });

    composer().vm.$emit('anexar', foto);
    await flushPromises();
    expect(composer().props('arquivos')).toHaveLength(1);

    expect(composer().props('onSend')('')).toBe(true);
    await flushPromises();

    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledWith(
      expect.objectContaining({
        message: 'AUTONOMIA_GUIDE.FILE.DEFAULT_MESSAGE',
        arquivos: ['foto-1'],
      })
    );
    expect(composer().props('arquivos')).toHaveLength(0);
    const balao = wrapper.findComponent({ name: 'GuideUserMessage' });
    expect(balao.find('img').attributes('src')).toBe('blob:local');
  });

  it('com gravação no campo, nenhuma outra mensagem sai (o áudio não se perde)', async () => {
    wrapper = mountGuide();
    await flushPromises();

    composer().vm.$emit('gravando', true);
    await flushPromises();

    expect(composer().props('onSend')('oi')).toBe(false);
    expect(AutonomiaGuideAPI.chat).not.toHaveBeenCalled();
    expect(useAlert).toHaveBeenCalledWith('AUTONOMIA_GUIDE.VOICE.FINISH_FIRST');
    const sugestoes = wrapper.findAll('[data-sugestao]');
    expect(sugestoes.length).toBeGreaterThan(0);
    sugestoes.forEach(sugestao =>
      expect(sugestao.attributes('disabled')).toBeDefined()
    );

    composer().vm.$emit('gravando', false);
    await flushPromises();
    expect(
      wrapper.find('[data-sugestao]').attributes('disabled')
    ).toBeUndefined();
  });

  it('a mensagem de voz sai mesmo com a gravação ainda marcada', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.transcrever.mockResolvedValue({ data: { texto: 'oi' } });
    wrapper = mountGuide();
    composer().vm.$emit('gravando', true);
    await flushPromises();

    expect(composer().props('onEnviarVoz')({ audio, duracao: 1 })).toBe(true);
  });

  it('o sexto anexo da conversa é recusado com aviso', async () => {
    let numero = 0;
    AutonomiaGuideAPI.enviarArquivo.mockImplementation(() => {
      numero += 1;
      return Promise.resolve({
        data: { signed_id: `a-${numero}`, nome: `a${numero}.pdf` },
      });
    });
    wrapper = mountGuide();

    for (let i = 1; i <= 5; i += 1) {
      composer().vm.$emit('anexar', new File(['x'], `a${i}.pdf`));
    }
    await flushPromises();
    expect(composer().props('vagas')).toBe(0);

    composer().vm.$emit('anexar', new File(['x'], 'a6.pdf'));
    await flushPromises();

    expect(AutonomiaGuideAPI.enviarArquivo).toHaveBeenCalledTimes(5);
    expect(useAlert).toHaveBeenCalledWith('AUTONOMIA_GUIDE.FILE.LIMIT');
  });

  it('arquivo recusado sai do campo, com o motivo, e não ocupa vaga', async () => {
    AutonomiaGuideAPI.enviarArquivo.mockRejectedValue({
      response: { status: 422, data: { error: 'Mande uma foto ou um PDF.' } },
    });
    wrapper = mountGuide();

    composer().vm.$emit('anexar', new File(['x'], 'a.exe'));
    await flushPromises();

    expect(composer().props()).toMatchObject({
      vagas: 5,
      arquivos: [],
      recado: 'Mande uma foto ou um PDF.',
    });
    expect(AutonomiaGuideAPI.enviarArquivo).toHaveBeenCalledTimes(1);
    expect(useAlert).not.toHaveBeenCalled();
  });

  it('arquivo grande demais nem sobe', async () => {
    wrapper = mountGuide();
    const grande = new File(['x'], 'a.pdf');
    Object.defineProperty(grande, 'size', { value: 25 * 1024 * 1024 + 1 });

    composer().vm.$emit('anexar', grande);
    await flushPromises();

    expect(AutonomiaGuideAPI.enviarArquivo).not.toHaveBeenCalled();
    expect(composer().props('recado')).toBe('AUTONOMIA_GUIDE.FILE.TOO_LARGE');
  });

  it('o composer avisa o limite e a tela mostra a mensagem', async () => {
    wrapper = mountGuide();

    composer().vm.$emit('limiteDeAnexos');

    expect(useAlert).toHaveBeenCalledWith('AUTONOMIA_GUIDE.FILE.LIMIT');
  });

  // #4083 — a pessoa envia com a foto ainda subindo.
  describe('mensagem enviada com o anexo ainda subindo', () => {
    let subidas;

    const guia = () => useAutonomiaGuideStore();
    const anexar = async nome => {
      composer().vm.$emit(
        'anexar',
        new File(['x'], nome, { type: 'image/png' })
      );
      await flushPromises();
    };
    const mandar = async texto => {
      expect(composer().props('onSend')(texto)).toBe(true);
      await flushPromises();
    };
    const enviadas = () =>
      AutonomiaGuideAPI.chat.mock.calls.map(([payload]) => payload.message);
    // A queda de rede só aparece depois da segunda tentativa, que sai sozinha.
    const cairARede = async () => {
      subidas.at(-1).reject(new Error('rede'));
      await vi.advanceTimersByTimeAsync(2000);
      subidas.at(-1).reject(new Error('rede'));
      await flushPromises();
    };

    beforeEach(() => {
      subidas = [];
      AutonomiaGuideAPI.enviarArquivo.mockImplementation(
        () =>
          new Promise((resolve, reject) => {
            subidas.push({
              pronto: id => resolve({ data: { signed_id: id } }),
              reject,
            });
          })
      );
      let pedidos = 0;
      AutonomiaGuideAPI.chat.mockImplementation(({ juntoDe, conversaId }) => {
        pedidos += 1;
        return Promise.resolve({
          data: {
            id: `pedido-${pedidos}`,
            status: 'pending',
            // Sem conversa, cada pedido abre uma.
            conversa_id: conversaId || 8 + pedidos,
            ...(juntoDe ? { junto_de: juntoDe } : {}),
          },
        });
      });
      AutonomiaGuideAPI.resposta.mockResolvedValue({
        data: { status: 'pending' },
      });
      wrapper = mountGuide();
    });

    it('o balão entra na hora, e a pergunta sai quando a foto termina', async () => {
      await anexar('logo.png');
      await mandar('usa este logo');

      expect(guia().messages[0]).toMatchObject({
        texto: 'usa este logo',
        anexos: [{ nome: 'logo.png', estado: 'subindo' }],
      });
      expect(composer().props()).toMatchObject({ arquivos: [], isBusy: false });
      expect(AutonomiaGuideAPI.chat).not.toHaveBeenCalled();

      subidas[0].pronto('foto-1');
      await flushPromises();

      expect(AutonomiaGuideAPI.chat).toHaveBeenCalledTimes(1);
      expect(AutonomiaGuideAPI.chat).toHaveBeenCalledWith(
        expect.objectContaining({
          message: 'usa este logo',
          arquivos: ['foto-1'],
          juntoDe: null,
        })
      );
      expect(composer().props('isBusy')).toBe(true);
      expect(guia().conversaAtual()).toBe(9);
    });

    it('com o Guia parado, o que ela escreve depois sai na ordem', async () => {
      await anexar('logo.png');
      await mandar('usa este logo');
      await mandar('na mensagem da Rita');
      expect(AutonomiaGuideAPI.chat).not.toHaveBeenCalled();

      subidas[0].pronto('foto-1');
      await flushPromises();

      expect(enviadas()).toEqual(['usa este logo', 'na mensagem da Rita']);
      expect(AutonomiaGuideAPI.chat).toHaveBeenLastCalledWith(
        expect.objectContaining({ juntoDe: 'pedido-1' })
      );
    });

    it('com o Guia trabalhando, o "pare" não espera a foto', async () => {
      await perguntar(wrapper, 'monta a mensagem');
      await anexar('logo.png');
      await mandar('usa este logo');
      await mandar('pare');

      expect(enviadas()).toEqual(['monta a mensagem', 'pare']);

      subidas[0].pronto('foto-1');
      await flushPromises();

      expect(AutonomiaGuideAPI.chat).toHaveBeenLastCalledWith(
        expect.objectContaining({
          message: 'usa este logo',
          arquivos: ['foto-1'],
          juntoDe: 'pedido-1',
        })
      );
    });

    it('a rede caiu: tenta de novo sozinho antes de incomodar', async () => {
      await anexar('logo.png');
      subidas[0].reject(new Error('rede'));
      await flushPromises();
      expect(composer().props('arquivos')[0].estado).toBe('subindo');

      await vi.advanceTimersByTimeAsync(2000);
      subidas[1].pronto('foto-1');
      await flushPromises();

      expect(composer().props('arquivos')[0].estado).toBe('pronto');
    });

    it('falhou no campo: um toque sobe de novo', async () => {
      await anexar('logo.png');
      await cairARede();
      expect(composer().props('arquivos')[0].estado).toBe('erro');

      composer().vm.$emit('subirDeNovo', composer().props('arquivos')[0].id);
      await flushPromises();
      subidas.at(-1).pronto('foto-1');
      await flushPromises();

      expect(composer().props('arquivos')[0].estado).toBe('pronto');
    });

    it('falhou depois de enviada: a mensagem espera com "Tentar de novo"', async () => {
      await anexar('logo.png');
      await mandar('usa este logo');
      await cairARede();

      expect(AutonomiaGuideAPI.chat).not.toHaveBeenCalled();
      await wrapper.find('[data-nao-enviada] button').trigger('click');
      await flushPromises();
      expect(wrapper.find('[data-nao-enviada]').exists()).toBe(false);
      subidas.at(-1).pronto('foto-1');
      await flushPromises();

      expect(AutonomiaGuideAPI.chat).toHaveBeenCalledTimes(1);
      expect(AutonomiaGuideAPI.chat).toHaveBeenCalledWith(
        expect.objectContaining({
          message: 'usa este logo',
          arquivos: ['foto-1'],
        })
      );
    });

    it('a internet caiu na hora de enviar: vai de novo como a mesma mensagem', async () => {
      await anexar('logo.png');
      await mandar('usa este logo');
      AutonomiaGuideAPI.chat.mockRejectedValueOnce(new Error('rede'));
      subidas[0].pronto('foto-1');
      await flushPromises();
      await wrapper.find('[data-nao-enviada] button').trigger('click');
      await flushPromises();

      const [primeira, segunda] = AutonomiaGuideAPI.chat.mock.calls.map(
        ([payload]) => payload
      );
      expect(primeira.pedidoId).toBeTruthy();
      expect(segunda.pedidoId).toBe(primeira.pedidoId);
      expect(segunda.arquivos).toEqual(['foto-1']);
      expect(guia().messages.map(m => m.texto)).toEqual(['usa este logo']);
    });

    it('a foto que entrou no trabalho de outra aba recebe a resposta dele', async () => {
      await anexar('logo.png');
      await mandar('usa este logo');
      AutonomiaGuideAPI.chat.mockResolvedValueOnce({
        data: { id: 'nova', status: 'pending', junto_de: 'de-outra-aba' },
      });
      subidas[0].pronto('foto-1');
      await flushPromises();
      await esperarUmaBusca();
      await flushPromises();

      expect(AutonomiaGuideAPI.resposta).toHaveBeenCalledWith('de-outra-aba');
    });

    it('a repetida é de antes: o "pare" vai para o pedido em curso', async () => {
      await anexar('logo.png');
      await mandar('usa este logo');
      AutonomiaGuideAPI.chat.mockRejectedValueOnce(new Error('rede'));
      subidas[0].pronto('foto-1');
      await flushPromises();
      await perguntar(wrapper, 'monta a mensagem');
      AutonomiaGuideAPI.chat.mockResolvedValueOnce({
        data: {
          id: 'de-antes',
          status: 'pending',
          conversa_id: 9,
          repetida: true,
        },
      });
      await wrapper.find('[data-nao-enviada] button').trigger('click');
      await flushPromises();
      await mandar('pare');

      expect(AutonomiaGuideAPI.chat).toHaveBeenLastCalledWith(
        expect.objectContaining({ message: 'pare', juntoDe: 'pedido-1' })
      );
    });

    it('a que já foi respondida como pergunta seguinte não traz a resposta outra vez', async () => {
      await perguntar(wrapper, 'monta a mensagem');
      AutonomiaGuideAPI.chat.mockRejectedValueOnce(new Error('rede'));
      await mandar('e mais uma');
      AutonomiaGuideAPI.resposta
        .mockResolvedValueOnce({
          data: {
            status: 'done',
            available: true,
            text: 'Montei.',
            seguinte: 'a-do-meio',
            tardias: ['a-do-meio'],
          },
        })
        .mockResolvedValue({
          data: { status: 'done', available: true, text: 'Fiz mais uma.' },
        });
      await esperarUmaBusca();
      await flushPromises();
      await esperarUmaBusca();
      await flushPromises();
      AutonomiaGuideAPI.chat.mockResolvedValueOnce({
        data: { id: 'a-do-meio', status: 'pending', repetida: true },
      });
      await wrapper.find('[data-nao-enviada] button').trigger('click');
      await flushPromises();
      await esperarUmaBusca();
      await flushPromises();

      expect(guia().messages.map(m => m.message.content)).toEqual([
        'monta a mensagem',
        'Montei.',
        'e mais uma',
        'Fiz mais uma.',
      ]);
    });

    it('a pergunta que falhou vai de novo igual; a foto nova espera no campo', async () => {
      AutonomiaGuideAPI.chat.mockRejectedValueOnce(new Error('rede'));
      await perguntar(wrapper, 'crie o contato da Rita');
      await anexar('logo.png');
      subidas[0].pronto('foto-1');
      await flushPromises();
      const deNovo = wrapper
        .findAll('button')
        .find(botao => botao.text().includes('AUTONOMIA_GUIDE.RETRY'));
      await deNovo.trigger('click');
      await flushPromises();

      const [primeira, segunda] = AutonomiaGuideAPI.chat.mock.calls.map(
        ([payload]) => payload
      );
      expect(segunda.message).toBe('crie o contato da Rita');
      expect(segunda.pedidoId).toBe(primeira.pedidoId);
      expect(segunda.arquivos).toEqual([]);
      expect(composer().props('arquivos')).toHaveLength(1);

      await mandar('usa este logo');
      expect(AutonomiaGuideAPI.chat).toHaveBeenLastCalledWith(
        expect.objectContaining({
          message: 'usa este logo',
          arquivos: ['foto-1'],
        })
      );
    });

    it('a falha que veio do servidor: a foto do campo também espera', async () => {
      AutonomiaGuideAPI.resposta.mockResolvedValueOnce({
        data: { status: 'failed' },
      });
      await perguntar(wrapper, 'crie o contato da Rita');
      await esperarUmaBusca();
      await flushPromises();
      await anexar('logo.png');
      subidas[0].pronto('foto-1');
      await flushPromises();
      await wrapper.find('[data-tentar-de-novo]').trigger('click');
      await flushPromises();

      expect(AutonomiaGuideAPI.chat).toHaveBeenCalledTimes(2);
      const [primeira, segunda] = AutonomiaGuideAPI.chat.mock.calls.map(
        ([payload]) => payload
      );
      expect(segunda.message).toBe('crie o contato da Rita');
      expect(segunda.arquivos).toEqual([]);
      expect(segunda.pedidoId).toBeTruthy();
      expect(segunda.pedidoId).not.toBe(primeira.pedidoId);
      expect(composer().props('arquivos')).toHaveLength(1);
    });

    it('a repetida entrou no pedido em curso, e ele falhou: a resposta dela fica com ela', async () => {
      AutonomiaGuideAPI.chat.mockResolvedValueOnce({
        data: { id: 'em-curso', status: 'pending' },
      });
      await perguntar(wrapper, 'monta a mensagem');
      AutonomiaGuideAPI.chat.mockRejectedValueOnce(new Error('rede'));
      await mandar('e mais uma');
      const id = AutonomiaGuideAPI.chat.mock.calls.at(-1)[0].pedidoId;
      AutonomiaGuideAPI.chat.mockResolvedValueOnce({
        data: { id, status: 'pending', junto_de: 'em-curso', repetida: true },
      });
      await wrapper.find('[data-nao-enviada] button').trigger('click');
      await flushPromises();
      AutonomiaGuideAPI.resposta
        .mockResolvedValueOnce({
          data: { status: 'failed', seguinte: id, tardias: [id] },
        })
        .mockResolvedValue({
          data: { status: 'done', available: true, text: 'Fiz mais uma.' },
        });
      await esperarUmaBusca();
      await flushPromises();
      await esperarUmaBusca();
      await flushPromises();

      expect(guia().messages.map(item => item.message.content)).toEqual([
        'monta a mensagem',
        'AUTONOMIA_GUIDE.ERROR',
        'e mais uma',
        'Fiz mais uma.',
      ]);
    });

    // A mensagem do meio chegou ao servidor, mas a tela não soube: ela aparece como
    // não enviada e vira a pergunta seguinte. -> o id com que saiu.
    describe('a mensagem que chegou sem a tela saber, e o pedido dela falhou', () => {
      const chegarSemATelaSaber = async ({ depois = [] } = {}) => {
        await perguntar(wrapper, 'monta a mensagem');
        AutonomiaGuideAPI.chat.mockRejectedValueOnce(new Error('rede'));
        await mandar('e mais uma');
        const id = AutonomiaGuideAPI.chat.mock.calls.at(-1)[0].pedidoId;
        const tardias = [id, ...depois];
        AutonomiaGuideAPI.resposta
          .mockResolvedValueOnce({
            data: {
              status: 'done',
              available: true,
              text: 'Montei.',
              seguinte: tardias.at(-1),
              tardias,
            },
          })
          .mockResolvedValue({ data: { status: 'failed' } });
        await esperarUmaBusca();
        await flushPromises();
        return id;
      };
      const tocarEmTentarDeNovo = async () => {
        await wrapper.find('[data-nao-enviada] button').trigger('click');
        await flushPromises();
      };
      const falhar = async () => {
        await esperarUmaBusca();
        await flushPromises();
      };
      // A falha aparece uma vez, logo depois da mensagem, e o botão manda a mensagem.
      const esperarAFalhaDela = () => {
        const { messages } = guia();
        expect(messages.map(item => item.message.content)).toEqual([
          'monta a mensagem',
          'Montei.',
          'e mais uma',
          'AUTONOMIA_GUIDE.ERROR',
        ]);
        expect(messages.at(-1).repetir).toBe('e mais uma');
        expect(wrapper.findAll('[data-tentar-de-novo]')).toHaveLength(1);
        expect(wrapper.find('[data-nao-enviada]').exists()).toBe(false);
      };

      it('repetida depois da falha', async () => {
        const id = await chegarSemATelaSaber();
        await falhar();
        expect(guia().messages.at(-1).repetir).toBe('e mais uma');
        AutonomiaGuideAPI.chat.mockResolvedValueOnce({
          data: { id, status: 'pending', repetida: true },
        });
        await tocarEmTentarDeNovo();
        await falhar();
        esperarAFalhaDela();
      });

      it('repetida enquanto o Guia trabalha nela', async () => {
        const id = await chegarSemATelaSaber();
        AutonomiaGuideAPI.chat.mockResolvedValueOnce({
          data: { id, status: 'pending', repetida: true },
        });
        await tocarEmTentarDeNovo();
        await falhar();
        await falhar();
        esperarAFalhaDela();
      });

      it('a falha chega enquanto a repetida viaja', async () => {
        const id = await chegarSemATelaSaber();
        let chegar;
        AutonomiaGuideAPI.chat.mockReturnValueOnce(
          new Promise(resolve => {
            chegar = resolve;
          })
        );
        await tocarEmTentarDeNovo();
        await falhar();
        chegar({ data: { id, status: 'pending', repetida: true } });
        await flushPromises();
        await falhar();
        esperarAFalhaDela();
      });

      it('repetida depois de outra pergunta: a falha vai para o fim com ela', async () => {
        const id = await chegarSemATelaSaber();
        await falhar();
        AutonomiaGuideAPI.resposta.mockResolvedValue({
          data: { status: 'done', available: true, text: 'São 3.' },
        });
        await perguntar(wrapper, 'quantos funis?');
        await falhar();
        AutonomiaGuideAPI.chat.mockResolvedValueOnce({
          data: { id, status: 'pending', repetida: true },
        });
        await tocarEmTentarDeNovo();

        expect(guia().messages.map(item => item.message.content)).toEqual([
          'monta a mensagem',
          'Montei.',
          'quantos funis?',
          'São 3.',
          'e mais uma',
          'AUTONOMIA_GUIDE.ERROR',
        ]);
        expect(wrapper.findAll('[data-tentar-de-novo]')).toHaveLength(1);
      });

      it('repetida enquanto o Guia responde outra pergunta: a falha espera a resposta', async () => {
        const id = await chegarSemATelaSaber();
        await falhar();
        AutonomiaGuideAPI.resposta.mockResolvedValue({
          data: { status: 'done', available: true, text: 'São 3.' },
        });
        await perguntar(wrapper, 'quantos funis?');
        AutonomiaGuideAPI.chat.mockResolvedValueOnce({
          data: { id, status: 'pending', repetida: true },
        });
        await tocarEmTentarDeNovo();
        await falhar();

        expect(guia().messages.map(item => item.message.content)).toEqual([
          'monta a mensagem',
          'Montei.',
          'quantos funis?',
          'São 3.',
          'e mais uma',
          'AUTONOMIA_GUIDE.ERROR',
        ]);
        expect(wrapper.findAll('[data-tentar-de-novo]')).toHaveLength(1);
      });

      it('repetida com outra que ainda espera resposta: a falha fica para o fim', async () => {
        const id = await chegarSemATelaSaber();
        await falhar();
        AutonomiaGuideAPI.resposta
          .mockResolvedValueOnce({
            data: { status: 'done', available: true, text: 'São 3.' },
          })
          .mockResolvedValue({
            data: { status: 'done', available: true, text: 'São 5.' },
          });
        await perguntar(wrapper, 'quantos funis?');
        AutonomiaGuideAPI.chat.mockRejectedValueOnce(new Error('rede'));
        await mandar('e quantas caixas?');
        const outra = AutonomiaGuideAPI.chat.mock.calls.at(-1)[0].pedidoId;
        AutonomiaGuideAPI.chat
          .mockResolvedValueOnce({
            data: { id, status: 'pending', repetida: true },
          })
          .mockResolvedValueOnce({
            data: { id: outra, status: 'pending', repetida: true },
          });
        await tocarEmTentarDeNovo();
        await tocarEmTentarDeNovo();
        await falhar();
        await falhar();

        expect(
          guia()
            .messages.slice(-3)
            .map(item => item.message.content)
        ).toEqual(['São 5.', 'e mais uma', 'AUTONOMIA_GUIDE.ERROR']);
        expect(wrapper.findAll('[data-tentar-de-novo]')).toHaveLength(1);
      });

      it('repetida com a última resposta perdida: a pessoa busca a resposta, e a falha desce depois', async () => {
        const id = await chegarSemATelaSaber();
        await falhar();
        AutonomiaGuideAPI.resposta
          .mockRejectedValueOnce(new Error('rede'))
          .mockResolvedValue({
            data: { status: 'done', available: true, text: 'São 3.' },
          });
        await perguntar(wrapper, 'quantos funis?');
        await falhar();
        // O aviso que chega depois não conta: o botão continua na resposta perdida.
        guia().addAssistantMessage({ content: 'Aviso.', aviso: { id: 1 } });
        AutonomiaGuideAPI.chat.mockResolvedValueOnce({
          data: { id, status: 'pending', repetida: true },
        });
        await tocarEmTentarDeNovo();
        expect(guia().messages.at(-2).retomar).toMatchObject({
          pergunta: 'quantos funis?',
        });

        await wrapper.find('[data-tentar-de-novo]').trigger('click');
        await falhar();

        expect(guia().messages.map(item => item.message.content)).toEqual([
          'monta a mensagem',
          'Montei.',
          'Aviso.',
          'quantos funis?',
          'São 3.',
          'e mais uma',
          'AUTONOMIA_GUIDE.ERROR',
        ]);
        expect(guia().messages.at(-1).repetir).toBe('e mais uma');
        expect(wrapper.findAll('[data-tentar-de-novo]')).toHaveLength(1);
      });

      it('ela entrou noutra pergunta, que falhou', async () => {
        const id = await chegarSemATelaSaber({ depois: ['a-ultima'] });
        await falhar();
        AutonomiaGuideAPI.chat.mockResolvedValueOnce({
          data: {
            id,
            status: 'pending',
            junto_de: 'a-ultima',
            repetida: true,
          },
        });
        await tocarEmTentarDeNovo();
        await falhar();
        esperarAFalhaDela();
      });
    });

    it('a mensagem com foto que não foi enviada vai de novo só com a foto dela', async () => {
      await anexar('logo.png');
      await mandar('usa este logo');
      await cairARede();
      await anexar('nova.png');
      subidas.at(-1).pronto('foto-do-campo');
      await flushPromises();
      await wrapper.find('[data-nao-enviada] button').trigger('click');
      await flushPromises();
      subidas.at(-1).pronto('foto-1');
      await flushPromises();

      expect(AutonomiaGuideAPI.chat).toHaveBeenCalledTimes(1);
      expect(AutonomiaGuideAPI.chat.mock.calls[0][0].arquivos).toEqual([
        'foto-1',
      ]);
      expect(composer().props('arquivos')).toHaveLength(1);
    });

    it('dois toques em enviar: a mensagem sai uma vez', async () => {
      await anexar('logo.png');
      await wrapper.find('textarea').setValue('usa este logo');
      const formulario = wrapper.findComponent({ name: 'GuideComposer' });
      formulario.find('form').trigger('submit');
      formulario.find('form').trigger('submit');
      await flushPromises();
      subidas[0].pronto('foto-1');
      await flushPromises();

      expect(enviadas()).toEqual(['usa este logo']);
      expect(guia().messages).toHaveLength(1);
    });

    it('fechou o painel com a foto subindo: a mensagem sai e fica na conversa', async () => {
      await anexar('logo.png');
      await mandar('usa este logo');
      mockPainel.value = false;
      await flushPromises();
      expect(wrapper.find('textarea').exists()).toBe(false);
      subidas[0].pronto('foto-1');
      await flushPromises();
      mockPainel.value = true;
      await flushPromises();

      expect(enviadas()).toEqual(['usa este logo']);
      expect(guia().messages).toMatchObject([{ texto: 'usa este logo' }]);
    });

    it('a que não foi enviada fica fora do histórico da pergunta seguinte', async () => {
      await anexar('logo.png');
      await mandar('usa este logo');
      await cairARede();
      await mandar('quem espera resposta?');

      expect(
        AutonomiaGuideAPI.chat.mock.calls[0][0].history
      ).not.toContainEqual({ role: 'user', content: 'usa este logo' });
    });

    // #4085 — sem sair, ela não respondeu ao que falta na campanha.
    it('a que não foi enviada não tira o botão do conserto', async () => {
      const conserto = {
        falta: 'Falta escolher quem vai receber.',
        rotulo: 'Dizer quem recebe',
        pedido: 'Quais públicos?',
      };
      guia().addAssistantMessage({
        content: 'Falta dizer quem recebe.',
        acao: { ...ACAO, descricao: { ...ACAO.descricao, conserto } },
      });
      await anexar('logo.png');
      await mandar('usa este logo');
      await cairARede();

      expect(findByLabel(wrapper, conserto.rotulo)).toBeTruthy();
    });

    it('recusada depois de enviada: o texto e os bons voltam para o campo', async () => {
      await anexar('logo.png');
      await anexar('planilha.exe');
      await mandar('usa este logo');
      subidas[0].pronto('foto-1');
      subidas[1].reject({
        response: { status: 422, data: { error: 'Mande uma foto ou um PDF.' } },
      });
      await flushPromises();

      expect(AutonomiaGuideAPI.chat).not.toHaveBeenCalled();
      expect(guia().messages).toHaveLength(0);
      expect(composer().props('recado')).toBe('Mande uma foto ou um PDF.');
      expect(composer().props('arquivos')).toMatchObject([
        { nome: 'logo.png', estado: 'pronto' },
      ]);
      expect(composer().find('textarea').element.value).toBe('usa este logo');
    });

    it('"Nova conversa" com a foto subindo: a pergunta nova não espera', async () => {
      await anexar('logo.png');
      await mandar('usa este logo');
      wrapper.findComponent({ name: 'GuideHeader' }).vm.$emit('reset');
      await flushPromises();
      await mandar('quantos leads tenho?');

      expect(enviadas()).toEqual(['quantos leads tenho?']);
      expect(composer().props('isBusy')).toBe(true);
    });

    it('outra conversa em curso: a da foto não entra no pedido dela', async () => {
      await anexar('logo.png');
      await mandar('usa este logo');
      wrapper.findComponent({ name: 'GuideHeader' }).vm.$emit('reset');
      await flushPromises();
      await mandar('quantos leads tenho?');
      subidas[0].pronto('foto-1');
      await flushPromises();

      expect(AutonomiaGuideAPI.chat).toHaveBeenLastCalledWith(
        expect.objectContaining({
          message: 'usa este logo',
          juntoDe: null,
          conversaId: null,
        })
      );
      expect(guia().messages).toHaveLength(1);
    });

    it('a pergunta seguinte leva o arquivo da anterior, que ainda subia', async () => {
      await anexar('proposta.pdf');
      await mandar('lê esta proposta');
      await mandar('qual é a validade dela?');
      subidas[0].pronto('pdf-1');
      await flushPromises();

      expect(AutonomiaGuideAPI.chat).toHaveBeenLastCalledWith(
        expect.objectContaining({
          message: 'qual é a validade dela?',
          arquivos: ['pdf-1'],
        })
      );
    });

    it('"Nova conversa" antes de as duas saírem: ficam na mesma conversa', async () => {
      await anexar('logo.png');
      await mandar('usa este logo');
      await mandar('na mensagem da Rita');
      wrapper.findComponent({ name: 'GuideHeader' }).vm.$emit('reset');
      subidas[0].pronto('foto-1');
      await flushPromises();

      expect(enviadas()).toEqual(['usa este logo', 'na mensagem da Rita']);
      expect(AutonomiaGuideAPI.chat).toHaveBeenLastCalledWith(
        expect.objectContaining({
          conversaId: 9,
          juntoDe: 'pedido-1',
          arquivos: ['foto-1'],
        })
      );
      expect(guia().conversaAtual()).toBe(null);
    });

    it('a resposta chegou enquanto as fotos subiam: as duas descem, na ordem', async () => {
      AutonomiaGuideAPI.chat.mockImplementation(({ message, juntoDe }) =>
        Promise.resolve({
          data: {
            id: message,
            status: 'pending',
            // O primeiro pedido já terminou: não aceita mais ninguém.
            ...(juntoDe && juntoDe !== 'quem espera?'
              ? { junto_de: juntoDe }
              : {}),
          },
        })
      );
      await perguntar(wrapper, 'quem espera?');
      await anexar('a.png');
      await mandar('foto A');
      await anexar('b.png');
      await mandar('foto B');
      AutonomiaGuideAPI.resposta.mockResolvedValueOnce({
        data: { status: 'done', available: true, text: 'A Rita.' },
      });
      await esperarUmaBusca();
      subidas[0].pronto('foto-a');
      await flushPromises();
      subidas[1].pronto('foto-b');
      await flushPromises();

      expect(guia().messages.map(m => m.message.content)).toEqual([
        'quem espera?',
        'A Rita.',
        'foto A',
        'foto B',
      ]);
    });

    it('falhou com outra conversa na tela: ao voltar, vai de novo com a foto', async () => {
      await perguntar(wrapper, 'monta a mensagem');
      await anexar('logo.png');
      await mandar('usa este logo');
      wrapper.findComponent({ name: 'GuideHeader' }).vm.$emit('reset');
      await cairARede();
      AutonomiaGuideAPI.conversa.mockResolvedValueOnce({
        data: { id: 9, titulo: 'x', turnos: [] },
      });
      wrapper.findComponent({ name: 'GuideHeader' }).vm.$emit('historico');
      await flushPromises();
      wrapper.findComponent({ name: 'GuideHistorico' }).vm.$emit('abrir', 9);
      await flushPromises();

      expect(guia().messages).toMatchObject([
        { texto: 'usa este logo', anexos: [{ nome: 'logo.png' }] },
      ]);
      await wrapper.find('[data-nao-enviada] button').trigger('click');
      await flushPromises();
      subidas.at(-1).pronto('foto-1');
      await flushPromises();

      expect(AutonomiaGuideAPI.chat).toHaveBeenLastCalledWith(
        expect.objectContaining({
          message: 'usa este logo',
          arquivos: ['foto-1'],
        })
      );
    });

    it('voltou à conversa já com a resposta das duas: a segunda fica antes dela', async () => {
      await anexar('a.png');
      await mandar('foto A');
      await anexar('b.png');
      await mandar('foto B');
      wrapper.findComponent({ name: 'GuideHeader' }).vm.$emit('reset');
      let abrir;
      AutonomiaGuideAPI.conversa.mockReturnValueOnce(
        new Promise(resolve => {
          abrir = resolve;
        })
      );
      wrapper.findComponent({ name: 'GuideHeader' }).vm.$emit('historico');
      await flushPromises();
      wrapper.findComponent({ name: 'GuideHistorico' }).vm.$emit('abrir', 9);
      subidas[0].pronto('foto-a');
      subidas[1].pronto('foto-b');
      await flushPromises();
      abrir({
        data: {
          id: 9,
          titulo: 'x',
          turnos: [
            {
              id: 1,
              pedido_id: 'pedido-1',
              pergunta: 'foto A',
              resposta: 'Usei as duas.',
              status: 'done',
            },
          ],
        },
      });
      await flushPromises();

      expect(guia().messages.map(m => m.message.content)).toEqual([
        'foto A',
        'foto B',
        'Usei as duas.',
      ]);
    });

    it('trocou de conta antes de tentar de novo: o arquivo não vai para a outra', async () => {
      await anexar('logo.png');
      subidas[0].reject(new Error('rede'));
      await flushPromises();
      AutonomiaGuideAPI.accountIdFromRoute = '2';
      await vi.advanceTimersByTimeAsync(2000);
      delete AutonomiaGuideAPI.accountIdFromRoute;

      expect(AutonomiaGuideAPI.enviarArquivo).toHaveBeenCalledTimes(1);
    });

    it('o pedido terminou antes das duas fotos: a segunda entra na pergunta da primeira', async () => {
      AutonomiaGuideAPI.chat.mockImplementation(({ message, juntoDe }) =>
        Promise.resolve({
          data: {
            id: message,
            status: 'pending',
            conversa_id: 9,
            ...(juntoDe && juntoDe !== 'quem espera?'
              ? { junto_de: juntoDe }
              : {}),
          },
        })
      );
      await perguntar(wrapper, 'quem espera?');
      await anexar('a.png');
      await mandar('foto A');
      await anexar('b.png');
      await mandar('foto B');
      subidas[0].pronto('foto-a');
      await flushPromises();
      subidas[1].pronto('foto-b');
      await flushPromises();

      expect(
        AutonomiaGuideAPI.chat.mock.calls.map(([{ juntoDe }]) => juntoDe)
      ).toEqual([undefined, 'quem espera?', 'foto A']);
    });

    it('as duas fotos terminam juntas: um pedido por vez, e a segunda entra no da primeira', async () => {
      const aceitar = [];
      AutonomiaGuideAPI.chat.mockImplementation(
        ({ message, juntoDe }) =>
          new Promise(resolve => {
            aceitar.push(() =>
              resolve({
                data: {
                  id: message,
                  status: 'pending',
                  conversa_id: 9,
                  ...(juntoDe && juntoDe !== 'quem espera?'
                    ? { junto_de: juntoDe }
                    : {}),
                },
              })
            );
          })
      );
      await perguntar(wrapper, 'quem espera?');
      aceitar[0]();
      await flushPromises();
      await anexar('a.png');
      await mandar('foto A');
      await anexar('b.png');
      await mandar('foto B');
      subidas[0].pronto('foto-a');
      subidas[1].pronto('foto-b');
      await flushPromises();
      expect(enviadas()).toEqual(['quem espera?', 'foto A']);
      // O texto puro não fica atrás delas.
      await mandar('pare');
      expect(enviadas()).toEqual(['quem espera?', 'foto A', 'pare']);
      aceitar[1]();
      await flushPromises();

      expect(AutonomiaGuideAPI.chat).toHaveBeenLastCalledWith(
        expect.objectContaining({ message: 'foto B', juntoDe: 'foto A' })
      );
    });

    it('duas mensagens recusadas: o recado conta os dois arquivos', async () => {
      await anexar('a.zip');
      await mandar('lê este');
      await anexar('b.zip');
      await mandar('e este');
      const recusa = { response: { status: 422, data: { error: 'Não.' } } };
      subidas[0].reject(recusa);
      await flushPromises();
      subidas[1].reject(recusa);
      await flushPromises();

      expect(composer().props('recado')).toBe(
        'AUTONOMIA_GUIDE.FILE.REFUSED_MANY'
      );
    });

    it('dois arquivos recusados: um recado só', async () => {
      await anexar('a.zip');
      await anexar('b.zip');
      const recusa = { response: { status: 422, data: { error: 'Não.' } } };
      subidas.forEach(({ reject }) => reject(recusa));
      await flushPromises();

      expect(composer().props('recado')).toBe(
        'AUTONOMIA_GUIDE.FILE.REFUSED_MANY'
      );
    });
  });

  // #4083 — a foto colada no meio da resposta entra no trabalho em curso.
  it.each([
    ['usa este logo', 'usa este logo'],
    ['', 'AUTONOMIA_GUIDE.FILE.DEFAULT_MESSAGE'],
  ])(
    'com o Guia trabalhando, a foto sai junto com o texto "%s"',
    async (texto, message) => {
      AutonomiaGuideAPI.chat
        .mockResolvedValueOnce({ data: { id: 'pedido-1', status: 'pending' } })
        .mockResolvedValueOnce({
          data: { id: 'pedido-2', status: 'pending', junto_de: 'pedido-1' },
        });
      AutonomiaGuideAPI.resposta.mockResolvedValue({
        data: { status: 'pending' },
      });
      AutonomiaGuideAPI.enviarArquivo.mockResolvedValue({
        data: { signed_id: 'foto-1' },
      });
      wrapper = mountGuide();
      await perguntar(wrapper, 'monta a mensagem');
      composer().vm.$emit(
        'anexar',
        new File(['x'], 'a.png', { type: 'image/png' })
      );
      await flushPromises();

      expect(composer().props('onSend')(texto)).toBe(true);
      await flushPromises();

      expect(AutonomiaGuideAPI.chat).toHaveBeenLastCalledWith(
        expect.objectContaining({
          message,
          arquivos: ['foto-1'],
          anexos: [{ nome: 'a.png', tipo: 'imagem' }],
          juntoDe: 'pedido-1',
        })
      );
      const doMeio = useAutonomiaGuideStore().messages.at(-1);
      expect(doMeio.texto).toBe(texto);
      expect(doMeio.anexos).toHaveLength(1);
      expect(composer().props('arquivos')).toHaveLength(0);
    }
  );
});

// #861 — a conversa fica guardada: abrir o painel reabre a atual, e a pergunta
// seguinte continua a mesma conversa no servidor.
describe('AutonomiaGuideContainer — conversa guardada', () => {
  let wrapper;

  const turno = (extra = {}) => ({
    pedido_id: 'p1',
    pergunta: 'quantos funis?',
    anexos: [],
    status: 'done',
    resposta: 'São 3.',
    navegacoes: [],
    artigos: [],
    acao: null,
    acao_estado: null,
    acao_resultado: null,
    execucao: null,
    ...extra,
  });

  const conversaGuardada = turnos =>
    AutonomiaGuideAPI.conversaAtual.mockResolvedValueOnce({
      data: { id: 7, titulo: 'funis', turnos },
    });

  beforeEach(() => {
    vi.useFakeTimers();
  });

  afterEach(() => {
    wrapper?.unmount();
    useAutonomiaGuideStore().reset();
    vi.clearAllMocks();
    vi.useRealTimers();
  });

  it('reabre a conversa atual ao abrir o painel', async () => {
    conversaGuardada([turno()]);
    wrapper = mountGuide();
    await flushPromises();

    expect(AutonomiaGuideAPI.conversaAtual).toHaveBeenCalledOnce();
    expect(
      useAutonomiaGuideStore().messages.map(m => m.message.content)
    ).toEqual(['quantos funis?', 'São 3.']);
  });

  it('continua a mesma conversa na pergunta seguinte', async () => {
    conversaGuardada([turno()]);
    pedidoAberto();
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: {
        status: 'done',
        available: true,
        text: 'Vendas, Pós e Renovação.',
      },
    });
    wrapper = mountGuide();
    await flushPromises();

    await perguntar(wrapper, 'e quais são?');

    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledWith(
      expect.objectContaining({ conversaId: 7, message: 'e quais são?' })
    );
  });

  it('guarda a conversa que o servidor abriu na primeira pergunta', async () => {
    AutonomiaGuideAPI.chat.mockResolvedValue({
      data: { id: 'pedido-1', status: 'pending', conversa_id: 12 },
    });
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: { status: 'done', available: true, text: 'Oi!' },
    });
    wrapper = mountGuide();
    await flushPromises();

    await perguntar(wrapper, 'oi');
    await esperarUmaBusca();
    await flushPromises();

    expect(useAutonomiaGuideStore().conversaAtual()).toBe(12);
    expect(useAutonomiaGuideStore().messages[1].pedidoId).toBe('pedido-1');
  });

  it('volta a buscar a resposta de uma pergunta que ficou pendente', async () => {
    conversaGuardada([
      turno({ pedido_id: 'p9', status: 'pending', resposta: null }),
    ]);
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: { status: 'done', available: true, text: 'Chegou.' },
    });
    wrapper = mountGuide();
    await flushPromises();
    await esperarUmaBusca();
    await flushPromises();

    expect(AutonomiaGuideAPI.resposta).toHaveBeenCalledWith('p9');
    expect(useAutonomiaGuideStore().messages[1].message.content).toBe(
      'Chegou.'
    );
  });

  it('a ação que esperava confirmação volta com os botões, e confirmar guarda o desfecho', async () => {
    conversaGuardada([turno({ acao: ACAO })]);
    AutonomiaGuideAPI.executarAcao.mockResolvedValue({
      data: { mensagem: 'Pronto.' },
    });
    wrapper = mountGuide();
    await flushPromises();

    await findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CONFIRM').trigger(
      'click'
    );
    await flushPromises();

    expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledWith(
      expect.objectContaining({ acao: ACAO.nome, pedidoId: 'p1' })
    );
  });

  // #4083 — e a tela que embute o Guia relê o que a ação mudou.
  it('a ação que ficou sem desfecho busca o resultado sozinha e avisa a tela', async () => {
    conversaGuardada([turno({ acao: ACAO, acao_estado: 'comecou' })]);
    AutonomiaGuideAPI.executarAcao.mockRejectedValue({
      response: {
        status: 409,
        data: { acao_estado: 'feita', mensagem: 'Pronto.' },
      },
    });
    wrapper = mountGuide();
    await flushPromises();

    expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledOnce();
    expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledWith(
      expect.objectContaining({ pedidoId: 'p1', repeticao: true })
    );
    expect(wrapper.emitted('acaoConfirmada')).toEqual([[ACAO.nome]]);
  });

  it('se a conversa não abre, diz isso e deixa começar outra', async () => {
    AutonomiaGuideAPI.conversaAtual.mockRejectedValueOnce(new Error('rede'));
    wrapper = mountGuide();
    await flushPromises();

    expect(wrapper.find('[data-falhou-ao-abrir]').exists()).toBe(true);
    await findByLabel(wrapper, 'AUTONOMIA_GUIDE.HISTORY.START_NEW').trigger(
      'click'
    );

    expect(wrapper.find('[data-falhou-ao-abrir]').exists()).toBe(false);
    expect(wrapper.find('[data-sugestao]').exists()).toBe(true);
  });

  it('mostra o esqueleto só quando abrir demora', async () => {
    let abrir;
    AutonomiaGuideAPI.conversaAtual.mockReturnValueOnce(
      new Promise(resolve => {
        abrir = resolve;
      })
    );
    wrapper = mountGuide();
    await flushPromises();
    expect(wrapper.find('[data-esqueleto]').exists()).toBe(false);
    expect(wrapper.find('[data-sugestao]').exists()).toBe(false);

    await vi.advanceTimersByTimeAsync(300);
    expect(wrapper.find('[data-esqueleto]').exists()).toBe(true);

    abrir({ data: { id: 7, turnos: [turno()] } });
    await flushPromises();
    expect(wrapper.find('[data-esqueleto]').exists()).toBe(false);
  });

  it('"Nova conversa" começa outra sem apagar a guardada', async () => {
    conversaGuardada([turno()]);
    wrapper = mountGuide();
    await flushPromises();

    wrapper.findComponent({ name: 'GuideHeader' }).vm.$emit('reset');
    await flushPromises();

    expect(useAutonomiaGuideStore().conversaAtual()).toBeNull();
    expect(useAutonomiaGuideStore().messages).toHaveLength(0);
    expect(AutonomiaGuideAPI.apagarConversa).not.toHaveBeenCalled();
  });
});

// #859 — a mesma conversa embutida na tela de Automações.
describe('AutonomiaGuideContainer — embutido', () => {
  let wrapper;

  beforeEach(() => {
    vi.useFakeTimers();
  });

  afterEach(() => {
    wrapper?.unmount();
    useAutonomiaGuideStore().reset();
    vi.clearAllMocks();
    vi.useRealTimers();
    rotaAtual.name = 'home';
    delete rotaAtual.params;
    delete rotaAtual.meta;
  });

  const montarEmbutido = props =>
    mount(AutonomiaGuideContainer, {
      attachTo: document.body,
      props: { embutido: true, ...props },
      global: {
        mocks: { $t: key => key },
        directives: { onClickOutside: {}, onClickaway: {}, dompurifyHtml: {} },
      },
    });

  it('o painel lateral não abre por cima da tela que já traz a conversa', async () => {
    rotaAtual.meta = { guiaEmbutido: true };
    wrapper = mountGuide();
    await flushPromises();

    expect(wrapper.find('[role="complementary"]').exists()).toBe(false);
  });

  // #4083 — a mensagem com foto não se perde quando a tela embutida sai.
  describe('a tela saiu com o arquivo da mensagem ainda subindo', () => {
    let subida;

    const enviarESair = async () => {
      URL.createObjectURL = vi.fn(() => 'blob:local');
      URL.revokeObjectURL = vi.fn();
      AutonomiaGuideAPI.enviarArquivo.mockImplementation(
        () =>
          new Promise((resolve, reject) => {
            subida = { resolve, reject };
          })
      );
      rotaAtual.meta = { guiaEmbutido: true };
      wrapper = montarEmbutido({
        pedidoInicial: 'usa este logo',
        anexosIniciais: [new File(['x'], 'logo.png', { type: 'image/png' })],
      });
      await flushPromises();
      wrapper.unmount();
      rotaAtual.meta = {};
      wrapper = mountGuide();
      await flushPromises();
    };

    it('subiu: o painel lateral busca a resposta', async () => {
      pedidoAberto();
      AutonomiaGuideAPI.resposta.mockResolvedValue({
        data: { status: 'done', available: true, text: 'Pronto.' },
      });
      await enviarESair();
      subida.resolve({ data: { signed_id: 'foto-1' } });
      await flushPromises();
      await esperarUmaBusca();
      await flushPromises();

      expect(
        useAutonomiaGuideStore().messages.map(m => m.message.content)
      ).toEqual(['usa este logo', 'Pronto.']);
    });

    it('subiu e entrou no trabalho de outra aba: o painel busca a resposta dele', async () => {
      AutonomiaGuideAPI.chat.mockResolvedValue({
        data: { id: 'nova', status: 'pending', junto_de: 'de-outra-aba' },
      });
      AutonomiaGuideAPI.resposta.mockResolvedValue({
        data: { status: 'done', available: true, text: 'Pronto.' },
      });
      await enviarESair();
      subida.resolve({ data: { signed_id: 'foto-1' } });
      await flushPromises();
      await esperarUmaBusca();
      await flushPromises();

      expect(AutonomiaGuideAPI.resposta).toHaveBeenCalledWith('de-outra-aba');
      expect(
        useAutonomiaGuideStore().messages.map(m => m.message.content)
      ).toEqual(['usa este logo', 'Pronto.']);
    });

    it('duas perguntas próprias: o painel busca a resposta das duas, na ordem', async () => {
      URL.createObjectURL = vi.fn(() => 'blob:local');
      URL.revokeObjectURL = vi.fn();
      const subidas = [];
      AutonomiaGuideAPI.enviarArquivo.mockImplementation(
        () =>
          new Promise(resolve => {
            subidas.push(resolve);
          })
      );
      let pedidos = 0;
      // Ninguém entra no pedido do outro: cada pergunta é própria.
      AutonomiaGuideAPI.chat.mockImplementation(() => {
        pedidos += 1;
        return Promise.resolve({
          data: { id: `pedido-${pedidos}`, status: 'pending', conversa_id: 9 },
        });
      });
      AutonomiaGuideAPI.resposta.mockResolvedValue({
        data: { status: 'pending' },
      });
      rotaAtual.meta = { guiaEmbutido: true };
      wrapper = montarEmbutido({});
      await flushPromises();
      await perguntar(wrapper, 'quem espera?');
      const enviarComFoto = async (nome, texto) => {
        const campo = wrapper.findComponent({ name: 'GuideComposer' });
        campo.vm.$emit('anexar', new File(['x'], nome, { type: 'image/png' }));
        await flushPromises();
        expect(campo.props('onSend')(texto)).toBe(true);
        await flushPromises();
      };
      await enviarComFoto('a.png', 'foto A');
      await enviarComFoto('b.png', 'foto B');
      wrapper.unmount();
      rotaAtual.meta = {};
      wrapper = mountGuide();
      await flushPromises();
      subidas[0]({ data: { signed_id: 'a' } });
      subidas[1]({ data: { signed_id: 'b' } });
      await flushPromises();
      AutonomiaGuideAPI.resposta.mockImplementation(id =>
        Promise.resolve({
          data: { status: 'done', available: true, text: `R de ${id}` },
        })
      );
      for (let i = 0; i < 4; i += 1) {
        // eslint-disable-next-line no-await-in-loop
        await esperarUmaBusca();
        // eslint-disable-next-line no-await-in-loop
        await flushPromises();
      }

      expect(
        useAutonomiaGuideStore()
          .messages.filter(m => m.message_type === 'assistant')
          .map(m => m.message.content)
      ).toEqual(['R de pedido-1', 'R de pedido-2', 'R de pedido-3']);
    });

    it('recusado: a mensagem fica como não enviada, com o texto', async () => {
      await enviarESair();
      subida.reject({ response: { status: 422, data: { error: 'Não.' } } });
      await flushPromises();

      expect(useAutonomiaGuideStore().messages).toMatchObject([
        { texto: 'usa este logo', naoEnviada: true },
      ]);
    });
  });

  it('pedido inicial com anexo grande demais: fica no campo e é dado como usado', async () => {
    const grande = new File(['x'], 'video.mp4');
    Object.defineProperty(grande, 'size', { value: 25 * 1024 * 1024 + 1 });
    wrapper = montarEmbutido({
      pedidoInicial: 'resume isto',
      anexosIniciais: [grande],
    });
    await flushPromises();

    expect(AutonomiaGuideAPI.chat).not.toHaveBeenCalled();
    expect(wrapper.find('textarea').element.value).toBe('resume isto');
    expect(wrapper.emitted('pedidoInicialEnviado')).toHaveLength(1);
  });

  it('o painel aberto some enquanto os Primeiros passos mostram o Guia, e volta', async () => {
    wrapper = mountGuide();
    await flushPromises();
    const painel = () => wrapper.find('[role="complementary"]').exists();
    expect(painel()).toBe(true);

    const tela = mount({
      setup() {
        useTelaComGuia();
        return () => null;
      },
    });
    await flushPromises();
    expect(painel()).toBe(false);

    tela.unmount();
    await flushPromises();
    expect(painel()).toBe(true);
  });

  // Decisão da integração do lote 10: a página de Automações começa limpa — não
  // traz de volta a conversa guardada do painel lateral.
  it('embutido começa limpo: não reabre a conversa guardada', async () => {
    rotaAtual.meta = { guiaEmbutido: true };
    AutonomiaGuideAPI.conversaAtual.mockResolvedValueOnce({
      data: {
        id: 7,
        titulo: 'funis',
        turnos: [{ id: 1, pergunta: 'quantos funis?', resposta: 'São 3.' }],
      },
    });
    wrapper = montarEmbutido();
    await flushPromises();

    expect(AutonomiaGuideAPI.conversaAtual).not.toHaveBeenCalled();
    expect(useAutonomiaGuideStore().messages).toHaveLength(0);
  });

  // Conta 16 (05/10/2026): ao editar a automação, o Guia abria em branco, sem a
  // conversa em que ela foi montada.
  const turnoDaAutomacao = {
    pedido_id: 'p9',
    pergunta: 'monte a automação de lead',
    anexos: [],
    status: 'done',
    resposta: 'Montei a automação.',
    navegacoes: [],
    artigos: [],
    acao: null,
  };

  it('na tela de uma automação, retoma a conversa em que ela foi montada', async () => {
    rotaAtual.meta = { guiaEmbutido: true };
    AutonomiaGuideAPI.conversaDaAutomacao.mockResolvedValueOnce({
      data: { id: 5, titulo: 'lead', turnos: [turnoDaAutomacao] },
    });
    wrapper = montarEmbutido({ automacaoId: 8 });
    await flushPromises();

    expect(AutonomiaGuideAPI.conversaDaAutomacao).toHaveBeenCalledWith(8);
    expect(useAutonomiaGuideStore().conversaAtual()).toBe(5);
    expect(
      useAutonomiaGuideStore().messages.map(m => m.message.content)
    ).toEqual(['monte a automação de lead', 'Montei a automação.']);
  });

  // #4083 — o painel lateral segue montado, escondido, atrás desta tela.
  it('a ação sem desfecho é buscada por esta tela, que relê o que mudou', async () => {
    rotaAtual.meta = { guiaEmbutido: true };
    AutonomiaGuideAPI.conversaDaAutomacao.mockResolvedValueOnce({
      data: {
        id: 5,
        titulo: 'lead',
        turnos: [
          {
            ...turnoDaAutomacao,
            acao: { nome: 'x', dados: {}, descricao: { frase: 'Ligar?' } },
            acao_estado: 'comecou',
          },
        ],
      },
    });
    AutonomiaGuideAPI.executarAcao.mockRejectedValue({
      response: {
        status: 409,
        data: { acao_estado: 'feita', mensagem: 'Pronto.' },
      },
    });
    const lateral = mountGuide();
    wrapper = montarEmbutido({ automacaoId: 8 });
    await flushPromises();
    lateral.unmount();

    expect(AutonomiaGuideAPI.executarAcao).toHaveBeenCalledOnce();
    expect(lateral.emitted('acaoConfirmada')).toBeUndefined();
    expect(wrapper.emitted('acaoConfirmada')).toEqual([['x']]);
  });

  it('a conversa que já está na tela (a que criou a automação) fica como está', async () => {
    rotaAtual.meta = { guiaEmbutido: true };
    const store = useAutonomiaGuideStore();
    store.hidratar({ id: 5, titulo: 'lead', turnos: [turnoDaAutomacao] }, {});
    AutonomiaGuideAPI.conversaDaAutomacao.mockResolvedValueOnce({
      data: { id: 5, titulo: 'lead', turnos: [] },
    });
    wrapper = montarEmbutido({ automacaoId: 8 });
    await flushPromises();

    expect(store.messages).toHaveLength(2);
  });

  it('embutido: sem cabeçalho, com as sugestões e a introdução da tela', async () => {
    rotaAtual.meta = { guiaEmbutido: true };
    wrapper = montarEmbutido({
      sugestoes: [{ rotulo: 'Agradecer', pergunta: 'Quero agradecer' }],
      introducao: 'Conte o que automatizar.',
    });
    await flushPromises();

    expect(wrapper.find('[role="region"]').exists()).toBe(true);
    expect(wrapper.findComponent({ name: 'GuideHeader' }).exists()).toBe(false);
    expect(wrapper.text()).toContain('Conte o que automatizar.');
    expect(wrapper.find('[data-sugestao]').text()).toBe('Agradecer');
  });

  it('manda o registro aberto, avisa a tela do que o Guia fez e não apaga a conversa ao sair', async () => {
    rotaAtual.name = 'automacoes_editar';
    rotaAtual.params = { accountId: '1', id: '42' };
    pedidoAberto();
    const execucao = {
      id: 9,
      passos: [{ acao: 'PATCH automation_rules/:id', ok: true, registro: 42 }],
    };
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: { status: 'done', available: true, text: 'Liguei.', execucao },
    });
    wrapper = montarEmbutido();

    await perguntar(wrapper, 'liga esta');
    await esperarUmaBusca();
    await flushPromises();

    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledWith(
      expect.objectContaining({
        routeContext: 'automacoes_editar',
        routeParams: { accountId: '1', id: '42' },
      })
    );
    expect(wrapper.emitted('execucao')).toEqual([[execucao]]);

    wrapper.unmount();
    wrapper = null;
    expect(useAutonomiaGuideStore().messages).toHaveLength(2);
  });

  it('o modelo escolhido na lista vira a primeira pergunta, uma vez só', async () => {
    pedidoAberto();
    wrapper = montarEmbutido({ pedidoInicial: 'Quero agradecer' });
    await flushPromises();

    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledOnce();
    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledWith(
      expect.objectContaining({ message: 'Quero agradecer' })
    );
  });
  it('avisa a tela quando o pedido inicial sai', async () => {
    pedidoAberto();
    wrapper = montarEmbutido({ pedidoInicial: 'Quero agradecer' });
    await flushPromises();

    expect(wrapper.emitted('pedidoInicialEnviado')).toHaveLength(1);
  });

  // #982 — prints e arquivos juntados na lista de Automações sobem antes e vão
  // junto com o pedido inicial.
  it('anexos iniciais sobem antes e saem junto com o pedido', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.enviarArquivo.mockResolvedValue({
      data: { signed_id: 'print-1', nome: 'print.png' },
    });
    const arquivo = new File(['x'], 'print.png', { type: 'image/png' });
    wrapper = montarEmbutido({
      pedidoInicial: 'Quero isto do print',
      anexosIniciais: [arquivo],
    });
    await flushPromises();

    expect(AutonomiaGuideAPI.enviarArquivo).toHaveBeenCalledWith(arquivo);
    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledWith(
      expect.objectContaining({
        message: 'Quero isto do print',
        arquivos: ['print-1'],
      })
    );
    expect(wrapper.emitted('pedidoInicialEnviado')).toHaveLength(1);
  });

  // #982 — na tela de Automações: balão azul de quem pede, respostas de um
  // toque depois da fala do Guia e nada de "Ir para a tela".
  it('respostas de um toque: com pergunta vão ao Guia, sem pergunta a tela decide', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: {
        status: 'done',
        available: true,
        text: 'Montei a automação.',
        navigations: [
          { route_name: 'automacoes_lista', params: {} },
          { route_name: 'labels_list', params: {}, botao: 'Ver a conversa' },
        ],
      },
    });
    wrapper = montarEmbutido({
      semTelas: true,
      respostasRapidas: [
        { chave: 'OTIMA', rotulo: 'Está ótima' },
        { chave: 'CURTA', rotulo: 'Mais curta', pergunta: 'Deixa mais curta.' },
      ],
    });
    expect(wrapper.find('[data-respostas-rapidas]').exists()).toBe(false);

    await perguntar(wrapper, 'agradecer quem encerrar');
    await esperarUmaBusca();
    await flushPromises();

    expect(wrapper.find('[data-respostas-rapidas]').exists()).toBe(true);
    expect(wrapper.text()).not.toContain('AUTONOMIA_GUIDE.GO_TO_SCREEN');
    // #4083 — o que ficou na dúvida leva a pessoa a conferir até aqui.
    expect(wrapper.text()).toContain('Ver a conversa');
    expect(
      wrapper.findComponent({ name: 'GuideUserMessage' }).props('destaque')
    ).toBe(true);

    await wrapper.find('[data-resposta="OTIMA"]').trigger('click');
    expect(wrapper.emitted('respostaRapida')).toEqual([['OTIMA']]);

    await wrapper.find('[data-resposta="CURTA"]').trigger('click');
    expect(AutonomiaGuideAPI.chat).toHaveBeenLastCalledWith(
      expect.objectContaining({ message: 'Deixa mais curta.' })
    );
  });

  // Revisão #859: a conversa embutida sai junto com a tela. Antes, a busca
  // parava e a resposta (e o que o Guia fez) nunca entrava na conversa.
  it('sair da tela no meio da resposta: o painel lateral termina de buscar', async () => {
    rotaAtual.meta = { guiaEmbutido: true };
    pedidoAberto();
    AutonomiaGuideAPI.resposta
      .mockResolvedValueOnce({ data: { status: 'pending' } })
      .mockResolvedValue({
        data: { status: 'done', available: true, text: 'Criei a automação.' },
      });
    const painel = mountGuide();
    wrapper = montarEmbutido();

    await perguntar(wrapper, 'cria uma automação que etiqueta sinistro');
    await esperarUmaBusca();
    await flushPromises();
    wrapper.unmount();
    wrapper = null;
    await esperarUmaBusca();
    await flushPromises();

    const { messages } = useAutonomiaGuideStore();
    expect(messages).toHaveLength(2);
    expect(messages[1].message.content).toBe('Criei a automação.');
    expect(AutonomiaGuideAPI.resposta).toHaveBeenCalledWith('pedido-1');
    expect(useAutonomiaGuideStore().temPendente()).toBe(false);
    painel.unmount();
  });

  it('sair antes de o servidor aceitar a pergunta: o painel adota quando ela é aceita', async () => {
    rotaAtual.meta = { guiaEmbutido: true };
    let aceitar;
    AutonomiaGuideAPI.chat.mockReturnValue(
      new Promise(resolve => {
        aceitar = resolve;
      })
    );
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: { status: 'done', available: true, text: 'Pronto.' },
    });
    const painel = mountGuide();
    wrapper = montarEmbutido();

    await perguntar(wrapper, 'cria uma automação');
    wrapper.unmount();
    wrapper = null;
    aceitar({ data: { id: 'pedido-2', status: 'pending' } });
    await flushPromises();
    await esperarUmaBusca();
    await flushPromises();

    expect(AutonomiaGuideAPI.resposta).toHaveBeenCalledWith('pedido-2');
    expect(useAutonomiaGuideStore().messages[1].message.content).toBe(
      'Pronto.'
    );
    painel.unmount();
  });

  it('enquanto outra parte da tela espera a resposta, a pergunta nova entra no trabalho dela', async () => {
    rotaAtual.meta = { guiaEmbutido: true };
    pedidoAberto();
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: { status: 'pending' },
    });
    const painel = mountGuide();
    wrapper = montarEmbutido();
    await perguntar(wrapper, 'primeira');
    wrapper.unmount();
    wrapper = montarEmbutido();
    await flushPromises();

    await perguntar(wrapper, 'segunda');

    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledTimes(2);
    expect(AutonomiaGuideAPI.chat).toHaveBeenLastCalledWith(
      expect.objectContaining({ message: 'segunda', juntoDe: 'pedido-1' })
    );
    expect(
      wrapper.findComponent({ name: 'GuideComposer' }).props('isBusy')
    ).toBe(true);
    painel.unmount();
  });
});

// #934 — o que a pessoa tem aberto e selecionado vai junto da pergunta, e o ×
// da etiqueta tira só da próxima.
describe('AutonomiaGuideContainer — o que está na tela (#934)', () => {
  let wrapper;
  let tela;

  const TelaDoKanban = defineComponent({
    setup() {
      declararContexto({
        selecionados: () => ({
          recurso: 'crm/cards',
          ids: [881, 882],
          total: 12,
        }),
        filtros: { pipeline_id: 3 },
      });
      return () => h('div');
    },
  });

  beforeEach(() => {
    vi.useFakeTimers();
    rotaAtual.name = 'crm_kanban_index';
    rotaAtual.params = {};
    tela = mount(TelaDoKanban);
    pedidoAberto();
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: { status: 'done', available: true, text: 'Feito.' },
    });
  });

  afterEach(() => {
    wrapper?.unmount();
    tela?.unmount();
    useAutonomiaGuideStore().reset();
    vi.clearAllMocks();
    vi.useRealTimers();
    rotaAtual.name = 'home';
  });

  const perguntarEEsperar = async texto => {
    await perguntar(wrapper, texto);
    await esperarUmaBusca();
    await flushPromises();
  };

  const telaEnviada = vez => AutonomiaGuideAPI.chat.mock.calls[vez][0].tela;

  it('manda a seleção e os filtros, e o × tira só da próxima pergunta', async () => {
    wrapper = mountGuide();
    await flushPromises();
    expect(wrapper.find('[data-etiqueta-tela]').exists()).toBe(true);

    await perguntarEEsperar('move esses para Cotação');
    expect(telaEnviada(0)).toEqual({
      rota: 'crm_kanban_index',
      selecionados: { recurso: 'crm/cards', ids: [881, 882], total: 12 },
      filtros: { pipeline_id: 3 },
    });

    await wrapper.find('[data-etiqueta-tela-remover]').trigger('click');
    expect(wrapper.find('[data-etiqueta-tela]').exists()).toBe(false);
    await perguntarEEsperar('quantos cards tenho?');
    expect(telaEnviada(1)).toBeUndefined();

    expect(wrapper.find('[data-etiqueta-tela]').exists()).toBe(true);
    await perguntarEEsperar('e esses?');
    expect(telaEnviada(2).selecionados.total).toBe(12);
  });

  it('tela sem nada aberto ou selecionado não mostra etiqueta e manda só a rota', async () => {
    tela.unmount();
    tela = null;
    wrapper = mountGuide();
    await flushPromises();

    expect(wrapper.find('[data-etiqueta-tela]').exists()).toBe(false);
    await perguntarEEsperar('oi');
    expect(telaEnviada(0)).toEqual({ rota: 'crm_kanban_index' });
  });
});

describe('AutonomiaGuideContainer — pergunta pronta de outra tela (#977)', () => {
  let wrapper;

  const respostaPronta = () =>
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: { status: 'done', available: true, text: 'É em Canais.' },
    });

  const mensagens = () =>
    useAutonomiaGuideStore().messages.map(m => m.message.content);

  beforeEach(() => {
    vi.useFakeTimers();
    pedidoAberto();
    respostaPronta();
  });

  afterEach(() => {
    wrapper?.unmount();
    wrapper = null;
    usePedidoPendente().consumir();
    mockGuiaLigado.value = true;
    useAutonomiaGuideStore().reset();
    vi.clearAllMocks();
    vi.useRealTimers();
  });

  it('a pergunta pendente vira uma mensagem enviada uma vez só', async () => {
    useGuiaPedido().pedirAoGuia('Como conecto o WhatsApp?');
    wrapper = mountGuide();
    await flushPromises();
    await esperarUmaBusca();
    await flushPromises();

    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledOnce();
    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledWith(
      expect.objectContaining({ message: 'Como conecto o WhatsApp?' })
    );
    expect(mensagens()).toEqual(['Como conecto o WhatsApp?', 'É em Canais.']);
    expect(usePedidoPendente().pedido.value).toBe('');
  });

  it('com o painel já aberto, a pergunta que chega sai na hora', async () => {
    wrapper = mountGuide();
    await flushPromises();
    expect(AutonomiaGuideAPI.chat).not.toHaveBeenCalled();

    useGuiaPedido().pedirAoGuia('Criar um funil');
    await flushPromises();

    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledOnce();
    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledWith(
      expect.objectContaining({ message: 'Criar um funil' })
    );
  });

  it('espera o Guia ligar na conta', async () => {
    mockGuiaLigado.value = false;
    useGuiaPedido().pedirAoGuia('Criar um funil');
    wrapper = mountGuide();
    await flushPromises();
    expect(AutonomiaGuideAPI.chat).not.toHaveBeenCalled();

    mockGuiaLigado.value = true;
    await flushPromises();

    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledOnce();
  });

  // Mesma regra do campo de digitar: com pergunta em curso, avisa e não guarda.
  it('com uma pergunta em curso, descarta e avisa em vez de mandar depois', async () => {
    wrapper = mountGuide();
    await flushPromises();
    await perguntar(wrapper, 'quantos funis?');

    useGuiaPedido().pedirAoGuia('Criar um funil');
    await flushPromises();
    expect(useAlert).toHaveBeenCalledWith('AUTONOMIA_GUIDE.SENDING');
    expect(usePedidoPendente().pedido.value).toBe('');

    await esperarUmaBusca();
    await flushPromises();

    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledOnce();
    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledWith(
      expect.objectContaining({ message: 'quantos funis?' })
    );
  });

  it('clicar duas vezes envia uma vez só', async () => {
    wrapper = mountGuide();
    await flushPromises();

    useGuiaPedido().pedirAoGuia('conectar whatsapp');
    await flushPromises();
    useGuiaPedido().pedirAoGuia('conectar whatsapp');
    await flushPromises();
    await esperarUmaBusca();
    await flushPromises();

    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledOnce();
    expect(useAlert).toHaveBeenCalledWith('AUTONOMIA_GUIDE.SENDING');
    expect(usePedidoPendente().pedido.value).toBe('');
  });

  it('fechar o painel descarta a pergunta que esperava', async () => {
    // A conversa guardada ainda voltando: o pedido espera por ela.
    AutonomiaGuideAPI.conversaAtual.mockReturnValueOnce(new Promise(() => {}));
    useGuiaPedido().pedirAoGuia('Criar um funil');
    wrapper = mountGuide();
    await flushPromises();
    expect(usePedidoPendente().pedido.value).toBe('Criar um funil');

    mockGuiaLigado.value = false;
    await flushPromises();
    expect(usePedidoPendente().pedido.value).toBe('');

    mockGuiaLigado.value = true;
    await flushPromises();
    await esperarUmaBusca();
    await flushPromises();

    expect(AutonomiaGuideAPI.chat).not.toHaveBeenCalled();
  });

  // Mandar antes de a conversa guardada voltar faria ela trocar as mensagens e
  // cortar a resposta da pergunta pronta.
  it('espera a conversa guardada voltar e continua nela', async () => {
    AutonomiaGuideAPI.conversaAtual.mockResolvedValueOnce({
      data: {
        id: 7,
        titulo: 'funis',
        turnos: [
          {
            pedido_id: 'p1',
            pergunta: 'quantos funis?',
            anexos: [],
            status: 'done',
            resposta: 'São 3.',
            navegacoes: [],
            artigos: [],
          },
        ],
      },
    });
    useGuiaPedido().pedirAoGuia('Criar um funil');
    wrapper = mountGuide();
    await flushPromises();
    await esperarUmaBusca();
    await flushPromises();

    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledOnce();
    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledWith(
      expect.objectContaining({ conversaId: 7, message: 'Criar um funil' })
    );
    expect(mensagens()).toEqual([
      'quantos funis?',
      'São 3.',
      'Criar um funil',
      'É em Canais.',
    ]);
  });

  it('a conversa embutida não ouve o canal', async () => {
    useGuiaPedido().pedirAoGuia('Criar um funil');
    wrapper = mount(AutonomiaGuideContainer, {
      attachTo: document.body,
      props: { embutido: true },
      global: {
        mocks: { $t: key => key },
        directives: { onClickOutside: {}, onClickaway: {}, dompurifyHtml: {} },
      },
    });
    await flushPromises();

    expect(AutonomiaGuideAPI.chat).not.toHaveBeenCalled();
    expect(usePedidoPendente().pedido.value).toBe('Criar um funil');
  });

  it('trocar de conta descarta a pergunta que esperava', async () => {
    mockGuiaLigado.value = false;
    useGuiaPedido().pedirAoGuia('Criar um funil');
    wrapper = mountGuide();
    await flushPromises();

    mockContaAtual.value = 2;
    await flushPromises();
    mockGuiaLigado.value = true;
    await flushPromises();

    expect(usePedidoPendente().pedido.value).toBe('');
    expect(AutonomiaGuideAPI.chat).not.toHaveBeenCalled();
    mockContaAtual.value = 1;
    await flushPromises();
  });
});

// Entrega 2 da lista de valor: nunca deixar a pessoa no escuro.
describe('AutonomiaGuideContainer — nunca no escuro', () => {
  let wrapper;

  beforeEach(() => {
    vi.useFakeTimers();
  });

  afterEach(() => {
    wrapper?.unmount();
    wrapper = null;
    useAutonomiaGuideStore().reset();
    vi.clearAllMocks();
    vi.useRealTimers();
  });

  const conteudos = () =>
    useAutonomiaGuideStore().messages.map(m => [
      m.message_type,
      m.message.content,
    ]);

  it('deixa escrever enquanto o Guia trabalha', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: { status: 'pending' },
    });
    wrapper = mountGuide();

    const textarea = await perguntar(wrapper, 'cria três etiquetas');

    expect(textarea.attributes('readonly')).toBeUndefined();
    expect(textarea.attributes('placeholder')).toBe(
      'AUTONOMIA_GUIDE.PLACEHOLDER_WORKING'
    );
    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.WRITE_WHILE_WORKING');
  });

  // "Pensei melhor, pare": a mensagem entra no trabalho em curso, e a resposta
  // que vem é uma só — a do pedido que estava rodando.
  it('a mensagem do meio entra no trabalho em curso e recebe uma resposta só', async () => {
    AutonomiaGuideAPI.chat
      .mockResolvedValueOnce({ data: { id: 'pedido-1', status: 'pending' } })
      .mockResolvedValueOnce({
        data: { id: 'pedido-2', status: 'pending', junto_de: 'pedido-1' },
      });
    AutonomiaGuideAPI.resposta
      .mockResolvedValueOnce({ data: { status: 'pending' } })
      .mockResolvedValueOnce({
        data: { status: 'done', available: true, text: 'Parei.' },
      });
    wrapper = mountGuide();

    await perguntar(wrapper, 'cria três etiquetas');
    await perguntar(wrapper, 'pensei melhor, pare');
    await esperarUmaBusca();
    await esperarUmaBusca();
    await flushPromises();
    await esperarUmaBusca();
    await flushPromises();

    expect(AutonomiaGuideAPI.chat).toHaveBeenLastCalledWith(
      expect.objectContaining({
        message: 'pensei melhor, pare',
        juntoDe: 'pedido-1',
      })
    );
    expect(AutonomiaGuideAPI.resposta).not.toHaveBeenCalledWith('pedido-2');
    expect(conteudos()).toEqual([
      ['user', 'cria três etiquetas'],
      ['user', 'pensei melhor, pare'],
      ['assistant', 'Parei.'],
    ]);
  });

  // #4083 — esta aba não sabia que o Guia trabalhava em outra: a pergunta entrou
  // no pedido de lá, e a resposta dele aparece aqui também.
  it('a pergunta que entrou no trabalho de outra aba recebe a resposta dele', async () => {
    AutonomiaGuideAPI.chat.mockResolvedValueOnce({
      data: { id: 'pedido-2', status: 'pending', junto_de: 'pedido-1' },
    });
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: { status: 'done', available: true, text: 'Você tem 3 funis.' },
    });
    wrapper = mountGuide();

    await perguntar(wrapper, 'quantos funis?');
    await esperarUmaBusca();
    await flushPromises();

    expect(AutonomiaGuideAPI.chat.mock.calls[0][0].pedidoId).toBeTruthy();
    expect(AutonomiaGuideAPI.resposta).toHaveBeenCalledWith('pedido-1');
    expect(conteudos()).toEqual([
      ['user', 'quantos funis?'],
      ['assistant', 'Você tem 3 funis.'],
    ]);
  });

  // A mensagem chegou depois da última rodada: a resposta do pedido fica antes
  // dela, e a tela segue esperando a pergunta seguinte.
  it('mensagem que chegou depois da última rodada vira a pergunta seguinte', async () => {
    AutonomiaGuideAPI.chat
      .mockResolvedValueOnce({ data: { id: 'pedido-1', status: 'pending' } })
      .mockResolvedValueOnce({
        data: { id: 'pedido-2', status: 'pending', junto_de: 'pedido-1' },
      });
    AutonomiaGuideAPI.resposta.mockImplementation(id =>
      Promise.resolve({
        data:
          id === 'pedido-1'
            ? {
                status: 'done',
                available: true,
                text: 'Criei as três.',
                seguinte: 'pedido-2',
                tardias: ['pedido-2'],
              }
            : { status: 'done', available: true, text: 'Agora a quarta.' },
      })
    );
    wrapper = mountGuide();

    await perguntar(wrapper, 'cria três etiquetas');
    await perguntar(wrapper, 'e mais uma');
    await esperarUmaBusca();
    await flushPromises();
    await esperarUmaBusca();
    await flushPromises();

    expect(AutonomiaGuideAPI.resposta).toHaveBeenCalledWith('pedido-2');
    expect(conteudos()).toEqual([
      ['user', 'cria três etiquetas'],
      ['assistant', 'Criei as três.'],
      ['user', 'e mais uma'],
      ['assistant', 'Agora a quarta.'],
    ]);
  });

  it('mostra o que o Guia está fazendo agora', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: { status: 'pending', etapa: 'ler_da_conta' },
    });
    wrapper = mountGuide();

    await perguntar(wrapper, 'quantos contatos tenho?');
    await esperarUmaBusca();
    await flushPromises();

    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.STEP.READ_ACCOUNT');
    expect(wrapper.text()).not.toContain('AUTONOMIA_GUIDE.THINKING');
  });

  it('mostra a resposta enquanto ela é escrita e a troca pela final', async () => {
    const chegou = dados =>
      emitter.emit(BUS_EVENTS.GUIDE_PEDIDO_ANDAMENTO, {
        pedido_id: 'pedido-ao-vivo',
        rodada: 1,
        ...dados,
      });
    AutonomiaGuideAPI.chat.mockResolvedValue({
      data: { id: 'pedido-ao-vivo', status: 'pending' },
    });
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: { status: 'done', available: true, text: 'Você tem 12 contatos.' },
    });
    wrapper = mountGuide();

    await perguntar(wrapper, 'quantos contatos tenho?');
    chegou({ de: 0, texto: 'Você tem 12' });
    await flushPromises();
    expect(wrapper.find('[data-escrevendo]').exists()).toBe(true);
    expect(AutonomiaGuideAPI.resposta).not.toHaveBeenCalled();

    chegou({ fim: true });
    await flushPromises();
    expect(wrapper.find('[data-ao-vivo]').exists()).toBe(false);
    expect(conteudos()).toEqual([
      ['user', 'quantos contatos tenho?'],
      ['assistant', 'Você tem 12 contatos.'],
    ]);
  });

  // Sem o texto ao vivo (cabo fora), a resposta entra pronta.
  it('a resposta que chega pronta é mostrada pelo começo', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: { status: 'done', available: true, text: 'Você tem 12 contatos.' },
    });
    wrapper = mountGuide();
    await perguntar(wrapper, 'quantos contatos tenho?');

    const conversa = wrapper.find('[role="log"]').element;
    Object.defineProperties(conversa, {
      scrollHeight: { value: 2000 },
      clientHeight: { value: 500 },
    });
    conversa.scrollTop = 400;
    const medida = vi
      .spyOn(Element.prototype, 'getBoundingClientRect')
      .mockImplementation(function medir() {
        return { top: this === conversa ? 0 : 800 - conversa.scrollTop };
      });
    await esperarUmaBusca();
    await flushPromises();
    medida.mockRestore();

    // O começo da resposta (800) encosta no topo, com a folga de 16.
    expect(conversa.scrollTop).toBe(784);
  });

  it('a resposta que pede uma decisão chega com os botões e com o que vai mudar à vista', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: { status: 'done', available: true, text: 'Confira.', acao: ACAO },
    });
    wrapper = mountGuide();
    await perguntar(wrapper, 'manda a promoção amanhã');

    const conversa = wrapper.find('[role="log"]').element;
    Object.defineProperty(conversa, 'scrollHeight', { value: 2000 });
    await esperarUmaBusca();
    await flushPromises();

    expect(conversa.scrollTop).toBe(2000);
    const oQueMuda = wrapper.get('[data-o-que-muda]');
    expect(oQueMuda.text()).toContain(ACAO.descricao.frase);
    const preso = '[@container(min-height:276px)]:sticky';
    expect(oQueMuda.classes()).toContain(preso);
    expect(conversa.classList).toContain('isolate');

    await findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CANCEL').trigger(
      'click'
    );
    expect(oQueMuda.classes()).not.toContain(preso);
  });

  it('com outra pergunta na fila, a resposta pronta não sai de vista', async () => {
    AutonomiaGuideAPI.chat
      .mockResolvedValueOnce({ data: { id: 'pedido-1', status: 'pending' } })
      .mockResolvedValueOnce({ data: { id: 'pedido-2', status: 'pending' } });
    AutonomiaGuideAPI.resposta.mockImplementation(id =>
      Promise.resolve({
        data:
          id === 'pedido-1'
            ? { status: 'done', available: true, text: 'Resposta longa.' }
            : { status: 'pending' },
      })
    );
    wrapper = mountGuide();
    await perguntar(wrapper, 'quantos contatos tenho?');
    await perguntar(wrapper, 'e quantos funis?');

    const conversa = wrapper.find('[role="log"]').element;
    Object.defineProperties(conversa, {
      scrollHeight: { value: 3000 },
      clientHeight: { value: 500 },
    });
    conversa.scrollTop = 400;
    // A resposta entra no lugar do cartão de espera (800); o próximo cartão de
    // espera vai para depois dela.
    const medida = vi
      .spyOn(Element.prototype, 'getBoundingClientRect')
      .mockImplementation(function medir() {
        if (this === conversa) return { top: 0 };
        const depoisDaResposta =
          this.matches('[data-ao-vivo]') &&
          conversa.querySelector('[data-fala-do-guia]');
        return { top: (depoisDaResposta ? 2800 : 800) - conversa.scrollTop };
      });
    await esperarUmaBusca();
    await flushPromises();
    medida.mockRestore();

    expect(conversa.scrollTop).toBe(400);
  });

  // #4084 — tocou em "Ir para a tela": a conversa para nos passos, mesmo com a
  // resposta seguinte chegando.
  it.each([
    ['já rolava', 3000, 2500, 184],
    ['ainda cabia inteira', 500, 0, 0],
  ])(
    'seguindo os passos, a próxima resposta não tira a pessoa deles: a conversa %s',
    async (_, alturaAntes, rolagem, nosPassos) => {
      useAutonomiaGuideStore().addAssistantMessage({
        content: 'Vá em Etiquetas.',
        navigations: [
          {
            route_name: 'labels_list',
            params: {},
            highlight: null,
            rotulo: '',
          },
        ],
      });
      pedidoAberto();
      AutonomiaGuideAPI.resposta.mockResolvedValue({
        data: { status: 'done', available: true, text: 'Outra resposta.' },
      });
      wrapper = mountGuide();
      await perguntar(wrapper, 'e os funis?');

      const conversa = wrapper.find('[role="log"]').element;
      let altura = alturaAntes;
      let topo = rolagem;
      // Como no navegador: não rola além do que existe.
      Object.defineProperties(conversa, {
        scrollHeight: { get: () => altura },
        clientHeight: { value: 500 },
        scrollTop: {
          get: () => topo,
          set: valor => {
            topo = Math.max(0, Math.min(valor, altura - 500));
          },
        },
      });
      const primeira = conversa.querySelector('[data-fala]');
      const medida = vi
        .spyOn(Element.prototype, 'getBoundingClientRect')
        .mockImplementation(function medir() {
          if (this === conversa) return { top: 0 };
          return {
            top:
              (this === primeira ? nosPassos + 16 : 2000) - conversa.scrollTop,
          };
        });
      await findByLabel(wrapper, 'AUTONOMIA_GUIDE.GO_TO_SCREEN').trigger(
        'click'
      );
      expect(conversa.scrollTop).toBe(nosPassos);

      altura = 3000;
      await esperarUmaBusca();
      await flushPromises();
      medida.mockRestore();

      expect(conteudos()).toHaveLength(3);
      expect(conversa.scrollTop).toBe(nosPassos);
    }
  );

  it('Guia fora do ar fica escrito na conversa, com o Tentar de novo', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: { status: 'done', available: false },
    });
    wrapper = mountGuide();

    await perguntar(wrapper, 'oi');
    await esperarUmaBusca();
    await flushPromises();

    expect(conteudos()[1]).toEqual([
      'assistant',
      'AUTONOMIA_GUIDE.UNAVAILABLE',
    ]);
    expect(useAlert).not.toHaveBeenCalled();

    await wrapper.find('[data-tentar-de-novo]').trigger('click');
    await flushPromises();

    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledTimes(2);
    expect(AutonomiaGuideAPI.chat).toHaveBeenLastCalledWith(
      expect.objectContaining({ message: 'oi' })
    );
  });

  it('falha leva o Tentar de novo com a última pergunta', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: { status: 'failed' },
    });
    wrapper = mountGuide();

    await perguntar(wrapper, 'quantos funis?');
    await esperarUmaBusca();
    await flushPromises();

    expect(useAutonomiaGuideStore().messages[1].repetir).toBe('quantos funis?');
    expect(wrapper.find('[data-tentar-de-novo]').exists()).toBe(true);
  });

  // Revisão do #3144: o "Tentar de novo" manda a pergunta que falhou, não a
  // mensagem que a pessoa escreveu no meio do trabalho.
  it('Tentar de novo manda a pergunta do pedido que falhou', async () => {
    AutonomiaGuideAPI.chat
      .mockResolvedValueOnce({ data: { id: 'pedido-1', status: 'pending' } })
      .mockResolvedValueOnce({
        data: { id: 'pedido-2', status: 'pending', junto_de: 'pedido-1' },
      });
    AutonomiaGuideAPI.resposta
      .mockResolvedValueOnce({ data: { status: 'pending' } })
      .mockResolvedValueOnce({ data: { status: 'failed' } });
    wrapper = mountGuide();

    await perguntar(wrapper, 'cria três etiquetas');
    await perguntar(wrapper, 'chama a primeira de Quente');
    await esperarUmaBusca();
    await flushPromises();
    await esperarUmaBusca();
    await flushPromises();

    const falha = useAutonomiaGuideStore().messages.at(-1);
    expect(falha.message.content).toBe('AUTONOMIA_GUIDE.ERROR');
    expect(falha.repetir).toBe('cria três etiquetas');
  });

  it('a pergunta seguinte que falha repete o texto das mensagens que ela cobre', async () => {
    AutonomiaGuideAPI.chat
      .mockResolvedValueOnce({ data: { id: 'pedido-1', status: 'pending' } })
      .mockResolvedValueOnce({
        data: { id: 'pedido-2', status: 'pending', junto_de: 'pedido-1' },
      });
    AutonomiaGuideAPI.resposta.mockImplementation(id =>
      Promise.resolve({
        data:
          id === 'pedido-1'
            ? {
                status: 'done',
                available: true,
                text: 'Criei as três.',
                seguinte: 'pedido-2',
                tardias: ['pedido-2'],
              }
            : { status: 'failed' },
      })
    );
    wrapper = mountGuide();

    await perguntar(wrapper, 'cria três etiquetas');
    await perguntar(wrapper, 'e mais uma');
    await esperarUmaBusca();
    await flushPromises();
    await esperarUmaBusca();
    await flushPromises();

    expect(useAutonomiaGuideStore().messages.at(-1).repetir).toBe('e mais uma');
  });

  // A resposta retida não perde o que o Guia já preparou.
  it('resposta retida mantém a ação proposta e o Tentar de novo', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: {
        status: 'done',
        available: true,
        retido: true,
        text: '',
        acao: ACAO,
      },
    });
    wrapper = mountGuide();

    await perguntar(wrapper, 'cria o funil Vendas');
    await esperarUmaBusca();
    await flushPromises();

    expect(conteudos()[1]).toEqual(['assistant', 'AUTONOMIA_GUIDE.WITHHELD']);
    expect(findByLabel(wrapper, 'AUTONOMIA_GUIDE.ACTION.CONFIRM')).toBeTruthy();
    expect(wrapper.find('[data-tentar-de-novo]').exists()).toBe(true);
  });

  // Conserto pós-deploy do #3144: o Guia que já mexeu na conta não ganha
  // "Tentar de novo" — repetir faria tudo outra vez (contato em dobro).
  describe('o Guia já fez alguma coisa', () => {
    const FEITO = {
      id: 9,
      passos: [{ acao: 'criar_contato', frase: 'Criar Ana', ok: true }],
      pendencias: [],
      desfazivel: false,
    };

    const responderCom = async data => {
      pedidoAberto();
      AutonomiaGuideAPI.resposta.mockResolvedValue({ data });
      wrapper = mountGuide();
      await perguntar(wrapper, 'cria o contato Ana');
      await esperarUmaBusca();
      await flushPromises();
      return useAutonomiaGuideStore().messages.at(-1);
    };

    it('resposta retida com o que ele fez: mostra o cartão, sem Tentar de novo', async () => {
      const resposta = await responderCom({
        status: 'done',
        available: true,
        retido: true,
        text: '',
        execucao: FEITO,
      });

      expect(resposta).toMatchObject({
        message: { content: 'AUTONOMIA_GUIDE.DONE_NO_REPLY' },
        execucao: FEITO,
        repetir: null,
      });
      expect(wrapper.find('[data-tentar-de-novo]').exists()).toBe(false);
      expect(wrapper.emitted('execucao')).toEqual([[FEITO]]);
    });

    it('caiu depois de fazer: o fora do ar mostra o cartão, sem Tentar de novo', async () => {
      const resposta = await responderCom({
        status: 'done',
        available: false,
        execucao: FEITO,
      });

      expect(resposta).toMatchObject({
        message: { content: 'AUTONOMIA_GUIDE.DONE_NO_REPLY' },
        execucao: FEITO,
        repetir: null,
      });
      expect(wrapper.find('[data-tentar-de-novo]').exists()).toBe(false);
    });

    it.each([
      ['o trabalho caiu', { status: 'failed' }],
      ['o Guia saiu do ar', { status: 'done', available: false }],
      [
        'a resposta não veio',
        { status: 'done', available: true, retido: true },
      ],
    ])(
      '%s depois de planejar a tarefa longa: mostra o cartão dela, sem Tentar de novo',
      async (_, desfecho) => {
        const tarefa = { id: 7, status: 'amostra_pronta' };
        const resposta = await responderCom({ ...desfecho, tarefa });

        expect(resposta).toMatchObject({
          message: { content: 'AUTONOMIA_GUIDE.DONE_NO_REPLY' },
          tarefa,
          repetir: null,
        });
        expect(wrapper.findComponent({ name: 'GuideTarefa' }).exists()).toBe(
          true
        );
        expect(wrapper.find('[data-tentar-de-novo]').exists()).toBe(false);
      }
    );

    it('o trabalho falhou depois de agir: mostra o cartão, sem Tentar de novo', async () => {
      const resposta = await responderCom({
        status: 'failed',
        execucao: FEITO,
      });

      expect(resposta).toMatchObject({
        message: { content: 'AUTONOMIA_GUIDE.DONE_NO_REPLY' },
        execucao: FEITO,
        repetir: null,
      });
      expect(wrapper.find('[data-tentar-de-novo]').exists()).toBe(false);
    });

    // O passo que não deu certo não mexeu na conta: repetir é seguro.
    it('passo que não deu certo mantém o Tentar de novo', async () => {
      const naoDeu = {
        ...FEITO,
        passos: [{ acao: 'criar_contato', frase: 'Criar Ana', ok: false }],
      };
      const resposta = await responderCom({
        status: 'done',
        available: false,
        execucao: naoDeu,
      });

      expect(resposta).toMatchObject({
        message: { content: 'AUTONOMIA_GUIDE.UNAVAILABLE' },
        repetir: 'cria o contato Ana',
      });
      expect(wrapper.find('[data-tentar-de-novo]').exists()).toBe(true);
    });
  });

  // A resposta se perdeu no caminho (rede): o Guia pode continuar trabalhando.
  // O botão volta a buscar a do mesmo pedido, sem mandar a pergunta outra vez.
  it('resposta perdida no caminho: Tentar de novo busca a do mesmo pedido', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.resposta
      .mockRejectedValueOnce(new Error('rede'))
      .mockResolvedValue({
        data: { status: 'done', available: true, text: 'Criei a Ana.' },
      });
    wrapper = mountGuide();

    await perguntar(wrapper, 'cria o contato Ana');
    await esperarUmaBusca();
    await flushPromises();

    expect(useAutonomiaGuideStore().messages.at(-1)).toMatchObject({
      repetir: null,
      retomar: { id: 'pedido-1', pergunta: 'cria o contato Ana' },
    });

    // #4084: um aviso que chega depois não tira o botão.
    useAutonomiaGuideStore().acrescentarAvisos([
      { aviso_id: 7, status: 'done', resposta: 'Uma caixa caiu.' },
    ]);
    await flushPromises();
    expect(wrapper.findAll('[data-tentar-de-novo]')).toHaveLength(1);

    await wrapper.find('[data-tentar-de-novo]').trigger('click');
    await esperarUmaBusca();
    await flushPromises();

    expect(AutonomiaGuideAPI.chat).toHaveBeenCalledTimes(1);
    expect(AutonomiaGuideAPI.resposta).toHaveBeenLastCalledWith('pedido-1');
    expect(conteudos()).toEqual([
      ['assistant', 'Uma caixa caiu.'],
      ['user', 'cria o contato Ana'],
      ['assistant', 'Criei a Ana.'],
    ]);
  });

  // #4083 — a pergunta que falhou fica na tela uma vez só, com a resposta logo depois.
  describe('"Tentar de novo" não repete a mensagem da pessoa', () => {
    const responder = text =>
      AutonomiaGuideAPI.resposta.mockResolvedValue({
        data: { status: 'done', available: true, text },
      });
    const tocar = async () => {
      await wrapper.find('[data-tentar-de-novo]').trigger('click');
      await flushPromises();
    };
    const chegar = async () => {
      await esperarUmaBusca();
      await flushPromises();
    };
    const idsMandados = () =>
      AutonomiaGuideAPI.chat.mock.calls.map(([payload]) => payload.pedidoId);

    it('só texto, e a resposta do envio se perdeu: o mesmo pedido, uma mensagem', async () => {
      AutonomiaGuideAPI.chat
        .mockRejectedValueOnce(new Error('rede'))
        .mockResolvedValue({ data: { id: 'pedido-1', status: 'pending' } });
      responder('São 3.');
      wrapper = mountGuide();
      await perguntar(wrapper, 'quantos funis?');
      await flushPromises();
      expect(conteudos()).toEqual([
        ['user', 'quantos funis?'],
        ['assistant', 'AUTONOMIA_GUIDE.ERROR'],
      ]);

      await tocar();
      expect(conteudos()).toEqual([['user', 'quantos funis?']]);
      await chegar();

      expect(conteudos()).toEqual([
        ['user', 'quantos funis?'],
        ['assistant', 'São 3.'],
      ]);
      const [primeiro, segundo] = idsMandados();
      expect(primeiro).toBeTruthy();
      expect(segundo).toBe(primeiro);
    });

    it('a internet continua fora: o aviso volta uma vez, e o próximo toque ainda é o mesmo pedido', async () => {
      AutonomiaGuideAPI.chat
        .mockRejectedValueOnce(new Error('rede'))
        .mockRejectedValueOnce(new Error('rede'))
        .mockResolvedValue({ data: { id: 'pedido-1', status: 'pending' } });
      responder('São 3.');
      wrapper = mountGuide();
      await perguntar(wrapper, 'quantos funis?');
      await flushPromises();
      await tocar();
      expect(conteudos()).toEqual([
        ['user', 'quantos funis?'],
        ['assistant', 'AUTONOMIA_GUIDE.ERROR'],
      ]);
      await tocar();
      await chegar();

      expect(conteudos()).toEqual([
        ['user', 'quantos funis?'],
        ['assistant', 'São 3.'],
      ]);
      expect(new Set(idsMandados()).size).toBe(1);
    });

    it('a internet voltou: a resposta vem sozinha, do mesmo pedido, sem repetir a mensagem', async () => {
      AutonomiaGuideAPI.chat
        .mockRejectedValueOnce(new Error('rede'))
        .mockResolvedValue({ data: { id: 'pedido-1', status: 'pending' } });
      responder('São 3.');
      wrapper = mountGuide();
      await perguntar(wrapper, 'quantos funis?');
      await flushPromises();
      window.dispatchEvent(new Event('online'));
      await flushPromises();
      await chegar();

      expect(conteudos()).toEqual([
        ['user', 'quantos funis?'],
        ['assistant', 'São 3.'],
      ]);
      expect(new Set(idsMandados()).size).toBe(1);
      window.dispatchEvent(new Event('online'));
      await flushPromises();
      expect(AutonomiaGuideAPI.chat).toHaveBeenCalledTimes(2);
    });

    it('a internet voltou e a busca é que tinha caído: volta a buscar, sem mandar de novo', async () => {
      pedidoAberto();
      AutonomiaGuideAPI.resposta.mockRejectedValueOnce(new Error('rede'));
      wrapper = mountGuide();
      await perguntar(wrapper, 'quantos funis?');
      await chegar();
      responder('São 3.');
      window.dispatchEvent(new Event('online'));
      await chegar();

      expect(conteudos()).toEqual([
        ['user', 'quantos funis?'],
        ['assistant', 'São 3.'],
      ]);
      expect(AutonomiaGuideAPI.chat).toHaveBeenCalledTimes(1);
    });

    it('a internet voltou antes de a ida velha cair: a resposta vem sozinha mesmo assim', async () => {
      let cair;
      AutonomiaGuideAPI.chat
        .mockReturnValueOnce(
          new Promise((_, reject) => {
            cair = reject;
          })
        )
        .mockResolvedValue({ data: { id: 'pedido-1', status: 'pending' } });
      responder('São 3.');
      wrapper = mountGuide();
      await perguntar(wrapper, 'quantos funis?');
      window.dispatchEvent(new Event('online'));
      await flushPromises();
      expect(AutonomiaGuideAPI.chat).toHaveBeenCalledTimes(1);

      cair(new Error('rede'));
      await flushPromises();
      await chegar();
      expect(conteudos()).toEqual([
        ['user', 'quantos funis?'],
        ['assistant', 'São 3.'],
      ]);
      expect(new Set(idsMandados()).size).toBe(1);
    });

    it('a internet voltou e a ida cai de novo: uma tentativa só, e o botão continua lá', async () => {
      AutonomiaGuideAPI.chat.mockRejectedValue(new Error('rede'));
      wrapper = mountGuide();
      await perguntar(wrapper, 'quantos funis?');
      await flushPromises();
      window.dispatchEvent(new Event('online'));
      await flushPromises();
      await flushPromises();

      expect(AutonomiaGuideAPI.chat).toHaveBeenCalledTimes(2);
      expect(wrapper.findAll('[data-tentar-de-novo]')).toHaveLength(1);
    });

    it('a pergunta que vai sozinha leva a tela de quando foi escrita, e não fecha o histórico', async () => {
      AutonomiaGuideAPI.chat
        .mockRejectedValueOnce(new Error('rede'))
        .mockResolvedValue({ data: { id: 'pedido-1', status: 'pending' } });
      responder('São 3.');
      rotaAtual.name = 'labels_list';
      wrapper = mountGuide();
      await perguntar(wrapper, 'quantos funis?');
      await flushPromises();
      rotaAtual.name = 'agent_list';
      wrapper.findComponent({ name: 'GuideHeader' }).vm.$emit('historico');
      await flushPromises();
      window.dispatchEvent(new Event('online'));
      await flushPromises();
      await chegar();

      const [primeira, segunda] = AutonomiaGuideAPI.chat.mock.calls.map(
        ([payload]) => payload
      );
      expect(primeira.routeContext).toBe('labels_list');
      expect(segunda.routeContext).toBe('labels_list');
      expect(segunda.tela).toEqual(primeira.tela);
      expect(
        wrapper.findComponent({ name: 'GuideHeader' }).props('vendoHistorico')
      ).toBe(true);
      expect(conteudos().at(-1)).toEqual(['assistant', 'São 3.']);
    });

    it('duas mensagens que falharam juntas voltam com a tela da última', () => {
      const store = useAutonomiaGuideStore();
      const tela = rota => () => ({ routeContext: rota });
      const primeira = store.addUserMessage('oi');
      const segunda = store.addUserMessage('move esse');
      store.contextoDaPergunta(primeira.id, tela('contacts'));
      store.contextoDaPergunta(segunda.id, tela('crm_card'));
      const falha = store.addAssistantMessage({
        content: 'falhou',
        repetir: 'oi\n\nmove esse',
      });
      const juntas = store.repetirPergunta(falha.id);
      expect(store.contextoDaPergunta(juntas.id, tela('outra'))).toEqual({
        routeContext: 'crm_card',
      });
    });

    it('a internet voltou com outra conversa abrindo: ela abre, e nada da antiga é mandado', async () => {
      AutonomiaGuideAPI.chat.mockRejectedValue(new Error('rede'));
      let abrir;
      AutonomiaGuideAPI.conversa.mockReturnValueOnce(
        new Promise(resolve => {
          abrir = resolve;
        })
      );
      wrapper = mountGuide();
      await perguntar(wrapper, 'quantos funis?');
      await flushPromises();
      wrapper.findComponent({ name: 'GuideHeader' }).vm.$emit('historico');
      await flushPromises();
      wrapper.findComponent({ name: 'GuideHistorico' }).vm.$emit('abrir', 9);
      await flushPromises();
      window.dispatchEvent(new Event('online'));
      await flushPromises();
      abrir({
        data: {
          id: 9,
          turnos: [
            {
              pergunta: 'oi',
              resposta: 'Olá!',
              status: 'done',
              pedido_id: 'p9',
            },
          ],
        },
      });
      await flushPromises();

      expect(AutonomiaGuideAPI.chat).toHaveBeenCalledTimes(1);
      expect(useAutonomiaGuideStore().conversaAtual()).toBe(9);
    });

    const embutida = () =>
      mount(AutonomiaGuideContainer, {
        attachTo: document.body,
        props: { embutido: true },
        global: {
          mocks: { $t: key => key },
          directives: {
            onClickOutside: {},
            onClickaway: {},
            dompurifyHtml: {},
          },
        },
      });

    it('na tela que traz a conversa: quem busca é ela, não o painel escondido', async () => {
      rotaAtual.meta = { guiaEmbutido: true };
      pedidoAberto();
      AutonomiaGuideAPI.resposta.mockRejectedValueOnce(new Error('rede'));
      const lateral = mountGuide();
      wrapper = embutida();
      await perguntar(wrapper, 'cria a etiqueta vip');
      await chegar();
      AutonomiaGuideAPI.resposta.mockResolvedValue({
        data: {
          status: 'done',
          available: true,
          text: 'Criei.',
          execucao: { passos: [] },
        },
      });
      window.dispatchEvent(new Event('online'));
      await chegar();

      expect(wrapper.emitted('execucao')).toHaveLength(1);
      expect(lateral.emitted('execucao')).toBeUndefined();
      lateral.unmount();
      delete rotaAtual.meta;
    });

    it('a pessoa sai dessa tela antes de a ida velha cair: o painel lateral busca', async () => {
      rotaAtual.meta = { guiaEmbutido: true };
      let cair;
      AutonomiaGuideAPI.chat
        .mockReturnValueOnce(
          new Promise((_, reject) => {
            cair = reject;
          })
        )
        .mockResolvedValue({ data: { id: 'pedido-1', status: 'pending' } });
      responder('São 3.');
      wrapper = mountGuide();
      const daTela = embutida();
      await perguntar(daTela, 'quantos funis?');
      window.dispatchEvent(new Event('online'));
      delete rotaAtual.meta;
      daTela.unmount();
      cair(new Error('rede'));
      await flushPromises();
      await chegar();

      expect(conteudos()).toEqual([
        ['user', 'quantos funis?'],
        ['assistant', 'São 3.'],
      ]);
      expect(new Set(idsMandados()).size).toBe(1);
    });

    it('a internet voltou e o servidor tinha dito que falhou: espera o toque', async () => {
      pedidoAberto();
      AutonomiaGuideAPI.resposta.mockResolvedValueOnce({
        data: { status: 'failed' },
      });
      wrapper = mountGuide();
      await perguntar(wrapper, 'quantos funis?');
      await chegar();
      window.dispatchEvent(new Event('online'));
      await flushPromises();

      expect(AutonomiaGuideAPI.chat).toHaveBeenCalledTimes(1);
      expect(wrapper.findAll('[data-tentar-de-novo]')).toHaveLength(1);
    });

    it('o servidor disse que falhou: outro pedido, na mesma mensagem', async () => {
      pedidoAberto();
      AutonomiaGuideAPI.resposta.mockResolvedValueOnce({
        data: { status: 'failed' },
      });
      wrapper = mountGuide();
      await perguntar(wrapper, 'quantos funis?');
      await chegar();
      responder('São 3.');
      await tocar();
      await chegar();

      expect(conteudos()).toEqual([
        ['user', 'quantos funis?'],
        ['assistant', 'São 3.'],
      ]);
      expect(new Set(idsMandados()).size).toBe(2);
    });

    it('a ação do aviso já rodou: o que foi feito continua na tela', async () => {
      pedidoAberto();
      AutonomiaGuideAPI.resposta.mockResolvedValueOnce({
        data: {
          status: 'done',
          available: true,
          retido: true,
          text: '',
          acao: ACAO,
        },
      });
      wrapper = mountGuide();
      await perguntar(wrapper, 'cria o funil Vendas');
      await chegar();
      const store = useAutonomiaGuideStore();
      store.marcarAcao(store.messages.at(-1).id, 'feita');
      await flushPromises();
      responder('Pronto.');
      await tocar();
      await chegar();

      expect(conteudos()).toEqual([
        ['user', 'cria o funil Vendas'],
        ['assistant', 'AUTONOMIA_GUIDE.WITHHELD'],
        ['user', 'cria o funil Vendas'],
        ['assistant', 'Pronto.'],
      ]);
    });
  });

  it('pedido que já venceu não oferece buscar de novo', async () => {
    pedidoAberto();
    AutonomiaGuideAPI.resposta.mockRejectedValue({ response: { status: 404 } });
    wrapper = mountGuide();

    await perguntar(wrapper, 'oi');
    await esperarUmaBusca();
    await flushPromises();

    expect(useAutonomiaGuideStore().messages.at(-1)).toMatchObject({
      repetir: null,
      retomar: null,
    });
    expect(wrapper.find('[data-tentar-de-novo]').exists()).toBe(false);
  });

  // O "pare" que não chegou: a pessoa precisa saber que o pedido anterior segue.
  it('mensagem do meio que não chega diz, e vai de novo com um toque', async () => {
    AutonomiaGuideAPI.chat
      .mockResolvedValueOnce({ data: { id: 'pedido-1', status: 'pending' } })
      .mockRejectedValueOnce({ response: { status: 503 } });
    AutonomiaGuideAPI.resposta.mockResolvedValue({
      data: { status: 'pending' },
    });
    wrapper = mountGuide();

    await perguntar(wrapper, 'cria três etiquetas');
    await perguntar(wrapper, 'pensei melhor, pare');
    await flushPromises();

    expect(useAutonomiaGuideStore().messages.at(-1)).toMatchObject({
      texto: 'pensei melhor, pare',
      naoEnviada: true,
    });
    AutonomiaGuideAPI.chat.mockResolvedValueOnce({
      data: { id: 'pedido-2', status: 'pending', junto_de: 'pedido-1' },
    });
    await wrapper.find('[data-nao-enviada] button').trigger('click');
    await flushPromises();
    expect(AutonomiaGuideAPI.chat).toHaveBeenLastCalledWith(
      expect.objectContaining({
        message: 'pensei melhor, pare',
        juntoDe: 'pedido-1',
      })
    );
  });

  // A mensagem do meio ainda ia quando a pessoa abriu outra conversa: o que
  // voltar é da anterior.
  describe('outra conversa aberta antes de a mensagem do meio voltar', () => {
    let voltar;
    let falhar;

    const cabecalho = evento =>
      wrapper.findComponent({ name: 'GuideHeader' }).vm.$emit(evento);
    const abrirGuardada = async id => {
      cabecalho('historico');
      await flushPromises();
      wrapper.findComponent({ name: 'GuideHistorico' }).vm.$emit('abrir', id);
      await flushPromises();
    };
    const guardada = (id, turnos) => ({ data: { id, titulo: 'x', turnos } });
    const turno = (pedido, pergunta, resposta) => ({
      pedido_id: pedido,
      pergunta,
      resposta,
      status: 'done',
    });

    beforeEach(async () => {
      AutonomiaGuideAPI.chat
        .mockResolvedValueOnce({
          data: { id: 'pedido-1', status: 'pending', conversa_id: 1 },
        })
        .mockImplementationOnce(
          () =>
            new Promise((resolve, reject) => {
              voltar = data => resolve({ data });
              falhar = reject;
            })
        );
      AutonomiaGuideAPI.resposta.mockResolvedValue({
        data: { status: 'pending' },
      });
      wrapper = mountGuide();
      await perguntar(wrapper, 'cria três etiquetas');
      await perguntar(wrapper, 'e mais uma');
    });

    it('voltou como pergunta própria: a resposta não cai na conversa nova', async () => {
      cabecalho('reset');
      AutonomiaGuideAPI.resposta.mockResolvedValue({
        data: { status: 'done', available: true, text: 'Criei a quarta.' },
      });
      voltar({ id: 'pedido-2', status: 'pending' });
      await flushPromises();
      await esperarUmaBusca();
      await flushPromises();

      expect(AutonomiaGuideAPI.resposta).not.toHaveBeenCalledWith('pedido-2');
      expect(conteudos()).toEqual([]);
    });

    it('voltou com erro: o "Tentar de novo" não cai na conversa nova', async () => {
      cabecalho('reset');
      falhar({ response: { status: 503 } });
      await flushPromises();

      expect(conteudos()).toEqual([]);
    });

    it('não chegou: ao voltar à conversa, a mensagem está lá com o "Tentar de novo"', async () => {
      cabecalho('reset');
      falhar({ response: { status: 503 } });
      await flushPromises();
      AutonomiaGuideAPI.conversa.mockResolvedValueOnce(
        guardada(1, [
          turno('pedido-1', 'cria três etiquetas', 'Criei as três.'),
        ])
      );
      await abrirGuardada(1);

      expect(conteudos()).toEqual([
        ['user', 'cria três etiquetas'],
        ['assistant', 'Criei as três.'],
        ['user', 'e mais uma'],
      ]);
      expect(useAutonomiaGuideStore().messages.at(-1).naoEnviada).toBe(true);
    });

    it('o envio deu erro, mas chegou: a conversa reaberta não a repete', async () => {
      cabecalho('reset');
      falhar(new Error('rede'));
      await flushPromises();
      AutonomiaGuideAPI.conversa.mockResolvedValueOnce(
        guardada(1, [turno('pedido-2', 'e mais uma', 'Criei a quarta.')])
      );
      await abrirGuardada(1);

      expect(conteudos()).toEqual([
        ['user', 'e mais uma'],
        ['assistant', 'Criei a quarta.'],
      ]);
    });

    it('não chegou, e o texto é igual ao de antes: ela volta do mesmo jeito', async () => {
      AutonomiaGuideAPI.chat.mockReturnValueOnce(
        new Promise((_, reject) => {
          falhar = reject;
        })
      );
      await perguntar(wrapper, 'cria três etiquetas');
      cabecalho('reset');
      falhar({ response: { status: 503 } });
      await flushPromises();
      AutonomiaGuideAPI.conversa.mockResolvedValueOnce(
        guardada(1, [
          turno('pedido-1', 'cria três etiquetas', 'Criei as três.'),
        ])
      );
      await abrirGuardada(1);

      expect(conteudos().slice(2)).toEqual([['user', 'cria três etiquetas']]);
      expect(useAutonomiaGuideStore().messages.at(-1).naoEnviada).toBe(true);
    });

    it('a pergunta em curso falha depois: o "Tentar de novo" é dela, não da que voltou', async () => {
      AutonomiaGuideAPI.conversa.mockResolvedValueOnce(
        guardada(1, [
          {
            ...turno('pedido-1', 'cria três etiquetas', null),
            status: 'pending',
          },
        ])
      );
      await abrirGuardada(1);
      voltar({ id: 'pedido-2', status: 'pending' });
      await flushPromises();
      AutonomiaGuideAPI.resposta.mockImplementation(id =>
        Promise.resolve({
          data: { status: id === 'pedido-1' ? 'failed' : 'pending' },
        })
      );
      await esperarUmaBusca();
      await flushPromises();

      expect(useAutonomiaGuideStore().messages.at(-1).repetir).toBe(
        'cria três etiquetas'
      );
    });

    it('a conversa reabriu já com a resposta: ela não aparece duas vezes', async () => {
      AutonomiaGuideAPI.conversa.mockResolvedValueOnce(
        guardada(1, [
          turno('pedido-1', 'cria três etiquetas', 'Criei as três.'),
          turno('pedido-2', 'e mais uma', 'Criei a quarta.'),
        ])
      );
      await abrirGuardada(1);
      voltar({ id: 'pedido-2', status: 'pending' });
      await flushPromises();
      await esperarUmaBusca();
      await flushPromises();

      expect(AutonomiaGuideAPI.resposta).not.toHaveBeenCalledWith('pedido-2');
      expect(conteudos()).toHaveLength(4);
    });

    it('já respondida junto: a mensagem volta antes da resposta', async () => {
      AutonomiaGuideAPI.conversa.mockResolvedValueOnce(
        guardada(1, [
          turno('pedido-1', 'cria três etiquetas', 'Criei as quatro.'),
        ])
      );
      await abrirGuardada(1);
      voltar({ id: 'pedido-2', status: 'pending', junto_de: 'pedido-1' });
      await flushPromises();

      expect(conteudos()).toEqual([
        ['user', 'cria três etiquetas'],
        ['user', 'e mais uma'],
        ['assistant', 'Criei as quatro.'],
      ]);
    });

    it('a resposta está lá quando a pessoa reabre a conversa anterior', async () => {
      cabecalho('reset');
      voltar({ id: 'pedido-2', status: 'pending' });
      await flushPromises();
      AutonomiaGuideAPI.conversa.mockResolvedValueOnce(
        guardada(1, [
          turno('pedido-1', 'cria três etiquetas', 'Criei as três.'),
          turno('pedido-2', 'e mais uma', 'Criei a quarta.'),
        ])
      );
      await abrirGuardada(1);

      expect(conteudos()).toEqual([
        ['user', 'cria três etiquetas'],
        ['assistant', 'Criei as três.'],
        ['user', 'e mais uma'],
        ['assistant', 'Criei a quarta.'],
      ]);
    });

    it('voltou enquanto outra conversa abria: ela abre, e só ela aparece', async () => {
      let abrir;
      AutonomiaGuideAPI.conversa.mockReturnValueOnce(
        new Promise(resolve => {
          abrir = resolve;
        })
      );
      await abrirGuardada(7);
      voltar({ id: 'pedido-2', status: 'pending' });
      await flushPromises();
      abrir(guardada(7, [turno('p7', 'quantos funis?', 'São 3.')]));
      await flushPromises();
      await esperarUmaBusca();
      await flushPromises();

      expect(AutonomiaGuideAPI.resposta).not.toHaveBeenCalledWith('pedido-2');
      expect(conteudos()).toEqual([
        ['user', 'quantos funis?'],
        ['assistant', 'São 3.'],
      ]);
    });

    it('a mesma conversa abria com o histórico de antes: a resposta aparece', async () => {
      let abrir;
      AutonomiaGuideAPI.conversa.mockReturnValueOnce(
        new Promise(resolve => {
          abrir = resolve;
        })
      );
      AutonomiaGuideAPI.resposta.mockResolvedValue({
        data: { status: 'done', available: true, text: 'Criei a quarta.' },
      });
      await abrirGuardada(1);
      voltar({ id: 'pedido-2', status: 'pending' });
      await flushPromises();
      abrir(
        guardada(1, [
          turno('pedido-1', 'cria três etiquetas', 'Criei as três.'),
        ])
      );
      await flushPromises();
      await esperarUmaBusca();
      await flushPromises();

      expect(conteudos()).toEqual([
        ['user', 'cria três etiquetas'],
        ['assistant', 'Criei as três.'],
        ['user', 'e mais uma'],
        ['assistant', 'Criei a quarta.'],
      ]);
    });

    // O servidor ainda não tinha a mensagem quando a conversa reabriu.
    describe('a pessoa reabriu a mesma conversa', () => {
      const criadas = turno(
        'pedido-1',
        'cria três etiquetas',
        'Criei as três.'
      );

      beforeEach(async () => {
        AutonomiaGuideAPI.conversa.mockResolvedValueOnce(
          guardada(1, [criadas])
        );
        await abrirGuardada(1);
      });

      it('a mensagem chegou: a resposta aparece, sem apagar o que está na tela', async () => {
        AutonomiaGuideAPI.resposta.mockResolvedValue({
          data: { status: 'done', available: true, text: 'Criei a quarta.' },
        });
        voltar({ id: 'pedido-2', status: 'pending' });
        await flushPromises();
        await esperarUmaBusca();
        await flushPromises();

        expect(AutonomiaGuideAPI.conversa).toHaveBeenCalledTimes(1);
        expect(conteudos()).toEqual([
          ['user', 'cria três etiquetas'],
          ['assistant', 'Criei as três.'],
          ['user', 'e mais uma'],
          ['assistant', 'Criei a quarta.'],
        ]);
      });

      it('há outra pergunta em curso: ela não é interrompida, e as duas são respondidas', async () => {
        AutonomiaGuideAPI.chat.mockResolvedValueOnce({
          data: { id: 'pedido-3', status: 'pending', conversa_id: 1 },
        });
        await perguntar(wrapper, 'quantas tenho?');
        AutonomiaGuideAPI.resposta.mockImplementation(id =>
          Promise.resolve({
            data: {
              status: 'done',
              available: true,
              text: id === 'pedido-3' ? 'Tem 3.' : 'Criei a quarta.',
            },
          })
        );
        voltar({ id: 'pedido-2', status: 'pending' });
        await flushPromises();
        await esperarUmaBusca();
        await flushPromises();
        await esperarUmaBusca();
        await flushPromises();

        expect(AutonomiaGuideAPI.conversa).toHaveBeenCalledTimes(1);
        expect(conteudos().slice(2)).toEqual([
          ['user', 'quantas tenho?'],
          ['user', 'e mais uma'],
          ['assistant', 'Tem 3.'],
          ['assistant', 'Criei a quarta.'],
        ]);
      });

      it('a outra pergunta não chegou ao servidor: a resposta em espera aparece', async () => {
        let falharEnvio;
        AutonomiaGuideAPI.chat.mockReturnValueOnce(
          new Promise((resolve, reject) => {
            falharEnvio = reject;
          })
        );
        AutonomiaGuideAPI.resposta.mockResolvedValue({
          data: { status: 'done', available: true, text: 'Criei a quarta.' },
        });
        await perguntar(wrapper, 'quantas tenho?');
        voltar({ id: 'pedido-2', status: 'pending' });
        await flushPromises();
        falharEnvio({ response: { status: 503 } });
        await flushPromises();
        await esperarUmaBusca();
        await flushPromises();

        expect(conteudos().at(-1)).toEqual(['assistant', 'Criei a quarta.']);
      });

      it('a outra pergunta não chegou: o "Tentar de novo" é dela, não da que voltou', async () => {
        let falharEnvio;
        AutonomiaGuideAPI.chat.mockReturnValueOnce(
          new Promise((resolve, reject) => {
            falharEnvio = reject;
          })
        );
        await perguntar(wrapper, 'quantas tenho?');
        voltar({ id: 'pedido-2', status: 'pending' });
        await flushPromises();
        falharEnvio({ response: { status: 503 } });
        await flushPromises();

        expect(useAutonomiaGuideStore().messages.at(-1).repetir).toBe(
          'quantas tenho?'
        );
      });

      it('um áudio em curso não é interrompido, e se ele falha a resposta aparece', async () => {
        URL.createObjectURL = vi.fn(() => 'blob:local');
        URL.revokeObjectURL = vi.fn();
        let falharAudio;
        AutonomiaGuideAPI.transcrever.mockReturnValueOnce(
          new Promise((resolve, reject) => {
            falharAudio = reject;
          })
        );
        AutonomiaGuideAPI.resposta.mockResolvedValue({
          data: { status: 'done', available: true, text: 'Criei a quarta.' },
        });
        wrapper.findComponent({ name: 'GuideComposer' }).props('onEnviarVoz')({
          audio: new Blob(['ogg'], { type: 'audio/ogg' }),
          duracao: 2,
        });
        voltar({ id: 'pedido-2', status: 'pending' });
        await flushPromises();
        expect(AutonomiaGuideAPI.conversa).toHaveBeenCalledTimes(1);

        falharAudio(new Error('rede'));
        await flushPromises();
        await esperarUmaBusca();
        await flushPromises();

        expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.VOICE.FAILED');
        expect(conteudos().at(-1)).toEqual(['assistant', 'Criei a quarta.']);
      });

      it('a mensagem não chegou: dá para tentar de novo', async () => {
        falhar({ response: { status: 503 } });
        await flushPromises();

        expect(useAutonomiaGuideStore().messages.at(-1)).toMatchObject({
          texto: 'e mais uma',
          naoEnviada: true,
        });
      });
    });

    it('a pessoa perguntou outra coisa com uma conversa abrindo: as duas são respondidas, na ordem', async () => {
      let abrir;
      AutonomiaGuideAPI.conversa.mockReturnValueOnce(
        new Promise(resolve => {
          abrir = resolve;
        })
      );
      await abrirGuardada(7);
      AutonomiaGuideAPI.chat.mockResolvedValueOnce({
        data: { id: 'pedido-3', status: 'pending', conversa_id: 1 },
      });
      await perguntar(wrapper, 'quantas tenho?');
      voltar({ id: 'pedido-2', status: 'pending' });
      await flushPromises();
      abrir(guardada(7, [turno('p7', 'quantos funis?', 'São 3.')]));
      await flushPromises();
      AutonomiaGuideAPI.resposta.mockImplementation(id =>
        Promise.resolve({
          data: { status: 'done', available: true, text: `resposta ${id}` },
        })
      );
      await esperarUmaBusca();
      await flushPromises();
      await esperarUmaBusca();
      await flushPromises();

      expect(conteudos().slice(-2)).toEqual([
        ['assistant', 'resposta pedido-2'],
        ['assistant', 'resposta pedido-3'],
      ]);
    });

    it('duas conversas abrindo: a mensagem que voltou não impede a última de abrir', async () => {
      const abrir = [];
      const abrindo = () =>
        new Promise(resolve => {
          abrir.push(resolve);
        });
      AutonomiaGuideAPI.conversa
        .mockImplementationOnce(abrindo)
        .mockImplementationOnce(abrindo);
      await abrirGuardada(7);
      await abrirGuardada(8);
      voltar({ id: 'pedido-2', status: 'pending' });
      await flushPromises();
      abrir[0](guardada(7, [turno('p7', 'quantos funis?', 'São 3.')]));
      await flushPromises();
      abrir[1](guardada(8, [turno('p8', 'quantos times?', 'São 2.')]));
      await flushPromises();

      expect(conteudos()).toEqual([
        ['user', 'quantos times?'],
        ['assistant', 'São 2.'],
      ]);
    });

    it('a outra conversa não abriu: a pergunta é respondida na que ficou', async () => {
      let recusar;
      AutonomiaGuideAPI.conversa.mockReturnValueOnce(
        new Promise((resolve, reject) => {
          recusar = reject;
        })
      );
      await abrirGuardada(7);
      voltar({ id: 'pedido-2', status: 'pending' });
      await flushPromises();
      AutonomiaGuideAPI.resposta.mockResolvedValue({
        data: { status: 'done', available: true, text: 'Criei a quarta.' },
      });
      recusar(new Error('sem rede'));
      await flushPromises();
      await esperarUmaBusca();
      await flushPromises();

      expect(AutonomiaGuideAPI.resposta).toHaveBeenLastCalledWith('pedido-2');
      expect(conteudos().at(-1)).toEqual(['assistant', 'Criei a quarta.']);
    });

    it('a pergunta que esperava na fila não é respondida na conversa aberta depois', async () => {
      voltar({ id: 'pedido-2', status: 'pending' });
      await flushPromises();
      AutonomiaGuideAPI.conversa.mockResolvedValueOnce(
        guardada(7, [turno('p7', 'quantos funis?', 'São 3.')])
      );
      await abrirGuardada(7);
      AutonomiaGuideAPI.chat.mockResolvedValueOnce({
        data: { id: 'pedido-3', status: 'pending' },
      });
      AutonomiaGuideAPI.resposta.mockResolvedValue({
        data: { status: 'done', available: true, text: 'Vendas.' },
      });
      await perguntar(wrapper, 'qual é o maior?');
      await esperarUmaBusca();
      await flushPromises();
      await esperarUmaBusca();
      await flushPromises();

      expect(AutonomiaGuideAPI.resposta).not.toHaveBeenCalledWith('pedido-2');
      expect(conteudos().at(-1)).toEqual(['assistant', 'Vendas.']);
    });
  });
});
