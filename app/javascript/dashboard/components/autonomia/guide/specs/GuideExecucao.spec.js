import { nextTick, ref } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import AutonomiaGuideAPI from 'dashboard/api/autonomiaGuide';
import GuideExecucao from '../GuideExecucao.vue';

vi.mock('vue-i18n', () => ({
  // O valor real que o Chatwoot guarda, com sublinhado (o Intl não aceita).
  useI18n: () => ({ t: key => key, locale: ref('pt_BR') }),
}));
const push = vi.fn();
vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ref(18),
}));
vi.mock('dashboard/api/autonomiaGuide', () => ({
  default: {
    desfazer: vi.fn(),
    cancelarCampanhaDoPasso: vi.fn(),
    cancelarCampanha: vi.fn(),
  },
}));

// #855 — o Guia age sem confirmação; o cartão é onde a pessoa vê o que mudou e
// volta atrás.
const execucao = (extra = {}) => ({
  id: 7,
  passos: [
    { frase: 'Criei a função Marketing.', ok: true },
    { frase: 'Apliquei a função à Ana.', ok: false },
  ],
  pendencias: [],
  desfazivel: true,
  desfeita_em: null,
  expira_em: '2026-10-07T18:00:00Z',
  criada_em: '2026-10-02T18:00:00Z',
  relatorio: null,
  ...extra,
});

const montar = props =>
  mount(GuideExecucao, {
    props: { execucao: execucao(), ...props },
    global: {
      mocks: {
        $t: (key, valores) =>
          valores ? `${key}:${JSON.stringify(valores)}` : key,
      },
      stubs: {
        Button: {
          props: ['label', 'disabled'],
          emits: ['click'],
          template:
            '<button :disabled="disabled" @click="$emit(\'click\')">{{ label }}</button>',
        },
      },
    },
  });

describe('GuideExecucao', () => {
  beforeEach(() => vi.clearAllMocks());

  // #4085 — ligada pelo cartão, a pessoa continua sabendo como parar.
  it('repete o aviso do cartão só no que não tem volta', () => {
    const aviso = 'Para parar, peça para desligar.';
    const ligada = execucao({
      passos: [{ frase: 'Liguei a automação.', ok: true, sem_volta: true }],
      desfazivel: false,
    });

    expect(
      montar({ execucao: ligada, aviso }).get('[data-test="aviso"]').text()
    ).toBe(aviso);
    expect(montar({ aviso }).find('[data-test="aviso"]').exists()).toBe(false);
  });

  it('diz o que o Desfazer não muda, antes e depois de desfazer', () => {
    const passos = [
      { frase: 'Criei a etiqueta VIP.', ok: true },
      { frase: 'Mandei a mensagem para a Ana.', ok: true, sem_volta: true },
      { frase: 'Mandei a mensagem para o Beto.', ok: false, sem_volta: true },
    ];
    const antes = montar({ execucao: execucao({ passos }) });
    const situacoes = wrapper =>
      wrapper.findAll('li').map(li => {
        const situacao = li.find('[data-test="situacao"]');
        return situacao.exists() ? situacao.text() : null;
      });
    const fica = 'AUTONOMIA_GUIDE.DONE.STAYS';
    const falhou = 'AUTONOMIA_GUIDE.DONE.STEP_NOT_DONE';
    expect(situacoes(antes)).toEqual([null, fica, falhou]);
    expect(antes.text()).toContain('AUTONOMIA_GUIDE.DONE.UNDO_REST');

    const depois = montar({
      execucao: execucao({
        passos,
        desfazivel: false,
        desfeita_em: '2026-10-03T10:00:00Z',
        relatorio: { desfeitas: 1, conflitos: [] },
      }),
    });
    expect(depois.find('[data-test="titulo"]').text()).toBe(
      'AUTONOMIA_GUIDE.DONE.UNDONE_COUNT'
    );
    expect(situacoes(depois)).toEqual([
      'AUTONOMIA_GUIDE.DONE.STEP_UNDONE',
      fica,
      falhou,
    ]);
    // O que voltou deixa de parecer feito, na tela e no leitor de tela.
    const feitos = wrapper =>
      wrapper
        .findAll('li')
        .map(li => [
          li.find('.i-lucide-check').exists(),
          li.text().includes('AUTONOMIA_GUIDE.DONE.STEP_OK'),
        ]);
    const [sim, nao] = [
      [true, true],
      [false, false],
    ];
    expect(feitos(antes)).toEqual([sim, sim, nao]);
    expect(feitos(depois)).toEqual([nao, sim, nao]);
  });

  it('sem nada para desfazer, não fala do Desfazer', () => {
    const passos = [{ frase: 'Mandei.', ok: true, sem_volta: true }];
    const wrapper = montar({
      execucao: execucao({ passos, desfazivel: false }),
    });
    expect(wrapper.find('[data-test="situacao"]').exists()).toBe(false);
  });

  it('lista cada passo, dizendo o que deu certo e o que não deu', () => {
    const texto = montar().text();

    expect(texto).toContain('Criei a função Marketing.');
    expect(texto).toContain('Apliquei a função à Ana.');
    expect(texto).toContain('AUTONOMIA_GUIDE.DONE.STEP_NOT_DONE');
  });

  it('desfaz e mostra que voltou ao que era', async () => {
    AutonomiaGuideAPI.desfazer.mockResolvedValue({
      data: {
        execucao: execucao({
          desfazivel: false,
          desfeita_em: '2026-10-02T18:05:00Z',
          relatorio: { desfeitas: 2, conflitos: [] },
        }),
      },
    });
    const wrapper = montar();

    await wrapper.find('button').trigger('click');
    await flushPromises();

    expect(AutonomiaGuideAPI.desfazer).toHaveBeenCalledWith(7);
    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.DONE.UNDONE');
    expect(wrapper.find('button').exists()).toBe(false);
  });

  it('o passo que ficou diz isso nele mesmo, sem a conta embaixo', () => {
    const wrapper = montar({
      execucao: execucao({
        passos: [
          { frase: 'Criei a etiqueta VIP.', ok: true },
          { frase: 'Mudei o time.', ok: true, ficou: 'tudo' },
          { frase: 'Mudei as caixas.', ok: true, ficou: 'parte' },
          {
            frase: 'Criei o time.',
            ok: true,
            ficou: 'tudo',
            porque: 'Tem conversas.',
          },
        ],
        desfazivel: false,
        desfeita_em: '2026-10-02T18:05:00Z',
        relatorio: {
          desfeitas: 2,
          conflitos: [
            { motivo: 'changed_after', passo: 1 },
            { motivo: 'changed_after', passo: 2 },
            { motivo: 'has_children', passo: 3, texto: 'Tem conversas.' },
          ],
        },
      }),
    });

    expect(
      wrapper.findAll('[data-test="situacao"]').map(item => item.text())
    ).toEqual([
      'AUTONOMIA_GUIDE.DONE.STEP_UNDONE',
      'AUTONOMIA_GUIDE.DONE.STEP_KEPT',
      'AUTONOMIA_GUIDE.DONE.STEP_KEPT_PART',
      'Tem conversas.',
    ]);
    expect(wrapper.find('.i-lucide-check').exists()).toBe(false);
    expect(wrapper.text()).not.toContain('AUTONOMIA_GUIDE.DONE.CONFLICTS');
    expect(wrapper.text().split('Tem conversas.')).toHaveLength(2);
    expect(wrapper.get('[data-test="titulo"]').text()).toBe(
      'AUTONOMIA_GUIDE.DONE.UNDONE_COUNT'
    );
  });

  it('a automação pausada só tira o "Desfeito" do passo dela', () => {
    const wrapper = montar({
      execucao: execucao({
        passos: [
          { frase: 'Mudei a etiqueta.', ok: true },
          { frase: 'Ajustei o bloco.', ok: true, pausou: true },
          { frase: 'Mudei o time.', ok: true, ficou: 'tudo' },
        ],
        desfazivel: false,
        desfeita_em: '2026-10-02T18:05:00Z',
        relatorio: {
          desfeitas: 2,
          conflitos: [
            { motivo: 'ficou_pausada', passo: 1, id: 42, texto: 'Desligada.' },
            { motivo: 'changed_after', passo: 2 },
          ],
        },
      }),
    });

    expect(
      wrapper
        .findAll('li')
        .map(li => li.find('[data-test="situacao"]'))
        .map(item => (item.exists() ? item.text() : null))
    ).toEqual([
      'AUTONOMIA_GUIDE.DONE.STEP_UNDONE',
      null,
      'AUTONOMIA_GUIDE.DONE.STEP_KEPT',
    ]);
    expect(wrapper.find('[data-test="pausada"]').exists()).toBe(true);
  });

  describe('campanha marcada', () => {
    const marcada = (situacao, cancela, frase = 'Marcada.') => ({
      id: 'pedido-1',
      passos: [{ acao: 'POST campaigns', frase, ok: true }],
      campanha: { situacao, cancela },
    });
    const botao = wrapper => wrapper.find('[data-cancelar-campanha]');

    it('um toque cancela, e o cartão diz como ficou', async () => {
      AutonomiaGuideAPI.cancelarCampanha.mockResolvedValue({
        data: { execucao: marcada('apagada', false, 'Foi cancelada.') },
      });
      const wrapper = montar({ execucao: marcada('marcada', true) });

      const cancelar = botao(wrapper);
      cancelar.trigger('click');
      cancelar.trigger('click');
      await flushPromises();

      expect(AutonomiaGuideAPI.cancelarCampanha.mock.calls).toEqual([
        ['pedido-1'],
      ]);
      expect(wrapper.text()).toContain('Foi cancelada.');
      expect(botao(wrapper).exists()).toBe(false);
      expect(wrapper.find('[role="alert"]').exists()).toBe(false);
    });

    // #4082 — pedidas direto, no meio de outras coisas do mesmo pedido.
    it('duas no mesmo pedido: cada uma tem o seu botão, cancela só ela, e o Desfazer continua', async () => {
      const passo = (nome, indice, situacao) => ({
        acao: 'POST campaigns',
        frase: `${nome} ${situacao}.`,
        ok: true,
        sem_volta: true,
        campanha: {
          passo: indice,
          nome,
          situacao,
          cancela: situacao === 'marcada',
        },
      });
      const pedido = natal =>
        execucao({
          passos: [
            { acao: 'POST labels', frase: 'Criei a etiqueta.', ok: true },
            passo('Natal', 1, natal),
            passo('Ano novo', 2, 'marcada'),
          ],
        });
      AutonomiaGuideAPI.cancelarCampanhaDoPasso.mockResolvedValue({
        data: { execucao: pedido('apagada') },
      });
      const wrapper = montar({ execucao: pedido('marcada') });
      const comBotao = () =>
        wrapper
          .findAll('li')
          .filter(um => um.find('[data-cancelar-campanha]').exists())
          .map(um => um.text());
      expect(comBotao()).toEqual([
        expect.stringContaining('Natal marcada.'),
        expect.stringContaining('Ano novo marcada.'),
      ]);

      await botao(wrapper).trigger('click');
      await flushPromises();

      expect(AutonomiaGuideAPI.cancelarCampanhaDoPasso.mock.calls).toEqual([
        [execucao().id, 1],
      ]);
      expect(wrapper.text()).toContain('Natal apagada.');
      expect(comBotao()).toEqual([
        expect.stringContaining('Ano novo marcada.'),
      ]);
      expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.DONE.UNDO');
      expect(wrapper.find('[role="alert"]').exists()).toBe(false);
    });

    it('pedida direto, não deu para cancelar: o erro fica na campanha tocada', async () => {
      const passo = (nome, indice) => ({
        acao: 'POST campaigns',
        frase: `${nome}.`,
        ok: true,
        campanha: { passo: indice, nome, situacao: 'marcada', cancela: true },
      });
      AutonomiaGuideAPI.cancelarCampanhaDoPasso.mockRejectedValue(
        new Error('rede')
      );
      const wrapper = montar({
        execucao: execucao({ passos: [passo('Natal', 0), passo('Ano', 1)] }),
      });

      await botao(wrapper).trigger('click');
      await flushPromises();

      expect(wrapper.findAll('[role="alert"]')).toHaveLength(1);
      expect(wrapper.findAll('li')[0].find('[role="alert"]').text()).toBe(
        'AUTONOMIA_GUIDE.DONE.CANCEL_CAMPAIGN_FAILED'
      );
      expect(
        wrapper.get(`#${botao(wrapper).attributes('aria-describedby')}`).text()
      ).toBe('Natal.');
    });

    it('não deu tempo: diz, e o botão sai', async () => {
      AutonomiaGuideAPI.cancelarCampanha.mockResolvedValue({
        data: { execucao: marcada('saindo', false, 'Já começou a sair.') },
      });
      const wrapper = montar({ execucao: marcada('marcada', true) });

      await botao(wrapper).trigger('click');
      await flushPromises();

      expect(wrapper.get('[role="alert"]').text()).toBe(
        'AUTONOMIA_GUIDE.DONE.CANCEL_CAMPAIGN_TOO_LATE'
      );
      expect(botao(wrapper).exists()).toBe(false);
    });

    it('pausada: cancela ali ou abre a tela dela', async () => {
      const parada = marcada('pausada', true);
      parada.campanha.tela = 'campaigns_email_index';
      const wrapper = montar({ execucao: parada });

      await wrapper.get('[data-ver-campanha]').trigger('click');

      expect(push).toHaveBeenCalledWith({
        name: 'campaigns_email_index',
        params: { accountId: 18 },
      });
      expect(botao(wrapper).exists()).toBe(true);
    });

    it.each([
      ['a rede caiu', () => Promise.reject(new Error('rede'))],
      [
        'a plataforma não cancelou',
        () => Promise.resolve({ data: { execucao: marcada('marcada', true) } }),
      ],
    ])('%s: avisa, e o botão continua', async (_, resposta) => {
      AutonomiaGuideAPI.cancelarCampanha.mockImplementation(resposta);
      const wrapper = montar({ execucao: marcada('marcada', true) });

      await botao(wrapper).trigger('click');
      await flushPromises();

      expect(wrapper.get('[role="alert"]').text()).toBe(
        'AUTONOMIA_GUIDE.DONE.CANCEL_CAMPAIGN_FAILED'
      );
      expect(botao(wrapper).exists()).toBe(true);
      expect(wrapper.text()).toContain('Marcada.');
    });
  });

  it('enquanto desfaz, o segundo toque não repete, e o prazo sai', async () => {
    AutonomiaGuideAPI.desfazer.mockReturnValue(new Promise(() => {}));
    const wrapper = montar();
    expect(wrapper.text()).toContain('7 de outubro');

    await wrapper.find('button').trigger('click');
    await wrapper.find('button').trigger('click');

    expect(AutonomiaGuideAPI.desfazer).toHaveBeenCalledTimes(1);
    expect(wrapper.text()).not.toContain('AUTONOMIA_GUIDE.DONE.UNTIL');
  });

  // Desfazer não apaga trabalho de outra pessoa — e a tela tem que dizer.
  it('avisa o que ficou porque alguém mexeu depois', () => {
    const wrapper = montar({
      execucao: execucao({
        desfazivel: false,
        desfeita_em: '2026-10-02T18:05:00Z',
        relatorio: { desfeitas: 1, conflitos: [{ motivo: 'changed_after' }] },
      }),
    });

    expect(wrapper.text()).toContain(
      'AUTONOMIA_GUIDE.DONE.CONFLICTS:{"count":1}'
    );
  });

  // #2889: o conflito que o servidor explica em frase aparece com a frase; a
  // contagem genérica fica só para os sem frase.
  it('mostra a frase de cada conflito explicado e conta só os outros', () => {
    const wrapper = montar({
      execucao: execucao({
        desfazivel: false,
        desfeita_em: '2026-10-02T18:05:00Z',
        relatorio: {
          desfeitas: 0,
          conflitos: [
            { motivo: 'changed_after' },
            {
              motivo: 'versao_mais_nova',
              texto: 'Alguém salvou uma versão mais nova depois.',
            },
          ],
        },
      }),
    });

    expect(wrapper.text()).toContain(
      'Alguém salvou uma versão mais nova depois.'
    );
    expect(wrapper.text()).toContain(
      'AUTONOMIA_GUIDE.DONE.CONFLICTS:{"count":1}'
    );
  });

  it('sem conflito sem frase, não mostra a contagem genérica', () => {
    const wrapper = montar({
      execucao: execucao({
        desfazivel: false,
        desfeita_em: '2026-10-02T18:05:00Z',
        relatorio: {
          desfeitas: 0,
          conflitos: [{ motivo: 'ficou_desligada', texto: 'Ficou desligada.' }],
        },
      }),
    });

    expect(wrapper.text()).toContain('Ficou desligada.');
    expect(wrapper.text()).not.toContain('AUTONOMIA_GUIDE.DONE.CONFLICTS');
  });

  // #4085: a automação que ficou pausada tem o botão que leva a ela.
  it('mostra o botão para ver e ligar a automação que ficou pausada', async () => {
    const texto = 'A automação "Lembrete" ficou pausada.';
    const wrapper = montar({
      execucao: execucao({
        desfazivel: false,
        desfeita_em: '2026-10-02T18:05:00Z',
        relatorio: {
          desfeitas: 1,
          conflitos: [{ motivo: 'ficou_pausada', id: 42, texto }],
        },
      }),
    });

    expect(wrapper.text().split(texto)).toHaveLength(2);
    expect(wrapper.text()).not.toContain('AUTONOMIA_GUIDE.DONE.CONFLICTS');
    await wrapper.find('[data-test="pausada"] button').trigger('click');

    expect(push).toHaveBeenCalledWith({
      name: 'automacoes_guia_editar',
      params: { accountId: 18, id: 42 },
      query: { ligar: '1' },
    });
  });

  it('acompanha o desfazer feito em outro lugar', async () => {
    const wrapper = montar();
    await wrapper.setProps({
      execucao: execucao({
        desfazivel: false,
        desfeita_em: '2026-10-02T18:05:00Z',
        relatorio: { desfeitas: 2, conflitos: [] },
      }),
    });

    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.DONE.UNDONE');
    expect(wrapper.find('button').exists()).toBe(false);
  });

  it('a que alguém já ligou aparece sem botão', () => {
    const wrapper = montar({
      execucao: execucao({
        desfazivel: false,
        desfeita_em: '2026-10-02T18:05:00Z',
        relatorio: {
          desfeitas: 1,
          conflitos: [
            {
              motivo: 'ficou_pausada',
              id: 42,
              ligada: true,
              nome: 'Lembrete',
              texto: 'Ficou pausada.',
            },
          ],
        },
      }),
    });

    expect(wrapper.text()).toContain(
      'AUTONOMIA_GUIDE.DONE.IS_ON:{"name":"Lembrete"}'
    );
    expect(wrapper.text()).not.toContain('Ficou pausada.');
    expect(wrapper.find('[data-test="pausada"] button').exists()).toBe(false);
    expect(wrapper.find('[data-test="titulo"]').text()).toBe(
      'AUTONOMIA_GUIDE.DONE.UNDONE_ALL_ON'
    );
  });

  it('só faltou religar: o título diz o que falta, e com outro conflito diz que foi só uma parte', async () => {
    const pausada = { motivo: 'ficou_pausada', id: 42, texto: 'Desligada.' };
    const com = conflitos =>
      execucao({
        desfazivel: false,
        desfeita_em: '2026-10-02T18:05:00Z',
        relatorio: { desfeitas: 1, conflitos },
      });
    const wrapper = montar({ execucao: com([pausada]) });
    const titulo = () => wrapper.find('[data-test="titulo"]').text();
    expect(titulo()).toContain('AUTONOMIA_GUIDE.DONE.UNDONE_TURN_ON');

    await wrapper.setProps({
      execucao: com([pausada, { motivo: 'has_children', texto: 'Ficou.' }]),
    });
    expect(titulo()).toBe('AUTONOMIA_GUIDE.DONE.UNDONE_PARTIAL');

    // O que foi apagado sem cópia também não voltou.
    await wrapper.setProps({
      execucao: { ...com([pausada]), pendencias: [{ motivo: 'sem_copia' }] },
    });
    expect(titulo()).toBe('AUTONOMIA_GUIDE.DONE.UNDONE_PARTIAL');
  });

  // #3140: com algo que ficou, a frase de cima não pode dizer "tudo voltou".
  const desfecho = wrapper => wrapper.find('[data-test="titulo"]');
  const fraseDoDesfecho = wrapper => desfecho(wrapper).text();
  // O verde é o "deu tudo certo"; só aparece quando nada ficou.
  const verde = wrapper => desfecho(wrapper).classes('text-n-teal-11');
  const desfeita = relatorio =>
    montar({
      execucao: execucao({
        desfazivel: false,
        desfeita_em: '2026-10-02T18:05:00Z',
        relatorio,
      }),
    });

  it('sem conflito, diz que tudo voltou', () => {
    const wrapper = desfeita({ desfeitas: 2, conflitos: [] });

    expect(fraseDoDesfecho(wrapper)).toBe('AUTONOMIA_GUIDE.DONE.UNDONE');
    expect(verde(wrapper)).toBe(true);
  });

  it('com conflito e algo desfeito, diz que desfez só uma parte', () => {
    const wrapper = desfeita({
      desfeitas: 1,
      conflitos: [{ motivo: 'has_children', texto: 'Isto ficou.' }],
    });

    expect(fraseDoDesfecho(wrapper)).toBe(
      'AUTONOMIA_GUIDE.DONE.UNDONE_PARTIAL'
    );
    expect(verde(wrapper)).toBe(false);
    expect(wrapper.text()).toContain('Isto ficou.');
  });

  it('com conflito e nada desfeito, diz que não deu para desfazer', () => {
    const wrapper = desfeita({
      desfeitas: 0,
      conflitos: [{ motivo: 'has_children', texto: 'Isto ficou.' }],
    });

    expect(fraseDoDesfecho(wrapper)).toBe('AUTONOMIA_GUIDE.DONE.UNDONE_NONE');
    expect(verde(wrapper)).toBe(false);
    expect(wrapper.text()).toContain('Isto ficou.');
  });

  it('avisa quando parte não tem volta', () => {
    const wrapper = montar({ execucao: execucao({ pendencias: ['labels'] }) });

    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.DONE.PARTIAL');
  });

  it('mostra o motivo da plataforma quando o desfazer é recusado', async () => {
    AutonomiaGuideAPI.desfazer.mockRejectedValue({
      response: { data: { error: 'Isto já foi desfeito.' } },
    });
    const wrapper = montar();

    await wrapper.find('button').trigger('click');
    await flushPromises();

    expect(wrapper.text()).toContain('Isto já foi desfeito.');
  });

  describe('com muitas mudanças', () => {
    const iguais = (quantas, frase, extra = {}) =>
      Array.from({ length: quantas }, () => ({ frase, ok: true, ...extra }));
    const arrumada = (extra = [], resto = {}) =>
      execucao({
        passos: [
          ...iguais(5, 'Passei uma conversa para o Rodrigo.'),
          ...iguais(9, 'Tirei uma etiqueta antiga do menu.'),
          { frase: 'Arquivei o funil Vendas (teste).', ok: true },
          { frase: 'Liguei o rodízio.', ok: true },
          ...extra,
        ],
        ...resto,
      });
    const falhou = { frase: 'Não consegui mudar o Site.', ok: false };
    const frases = wrapper => wrapper.findAll('li').map(li => li.text());

    it('chega fechado, com a falha e o Desfazer à vista, e abre com as iguais juntas', async () => {
      const wrapper = montar({ execucao: arrumada([falhou]) });

      expect(wrapper.get('[data-test="titulo"]').text()).toBe(
        'AUTONOMIA_GUIDE.DONE.TITLE_COUNT'
      );
      expect(frases(wrapper)).toHaveLength(1);
      expect(frases(wrapper)[0]).toContain(falhou.frase);
      expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.DONE.UNDO_ALL');

      await wrapper.get('[data-ver-lista]').trigger('click');
      const lista = wrapper.get('[data-test="lista"]');
      expect(lista.findAll('li')).toHaveLength(4);
      expect(
        lista.findAll('[data-test="vezes"]').map(item => item.text())
      ).toEqual([
        'AUTONOMIA_GUIDE.DONE.TIMES:{"count":5}',
        'AUTONOMIA_GUIDE.DONE.TIMES:{"count":9}',
      ]);
    });

    it('iguais juntas em até 3 linhas: não há o que esconder', () => {
      const wrapper = montar({
        execucao: execucao({ passos: iguais(12, 'Tirei uma etiqueta.') }),
      });
      expect(wrapper.find('[data-ver-lista]').exists()).toBe(false);
      expect(wrapper.findAll('li')).toHaveLength(1);
    });

    it('muitas mensagens viram uma conta, e os textos ficam na lista', async () => {
      const wrapper = montar({
        execucao: arrumada(
          Array.from({ length: 10 }, (_, n) => ({
            frase: `Escrevi para o cliente ${n}.`,
            texto: `Oi, ${n}`,
            ok: true,
            sem_volta: true,
          }))
        ),
      });
      expect(wrapper.findAll('li')).toHaveLength(1);
      expect(wrapper.get('[data-test="muitas"]').text()).toBe(
        'AUTONOMIA_GUIDE.DONE.MANY_MESSAGES'
      );
      expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.DONE.UNDO_REST');

      await wrapper.get('[data-ver-lista]').trigger('click');
      expect(wrapper.findAll('[data-test="texto"]')).toHaveLength(10);
    });

    it('desfeito com a lista fechada: o desfecho aparece, e o que ficou também', () => {
      const wrapper = montar({
        execucao: arrumada(
          [{ frase: 'Mudei o time.', ok: true, ficou: 'tudo' }],
          {
            desfazivel: false,
            desfeita_em: '2026-10-02T18:05:00Z',
            relatorio: {
              desfeitas: 16,
              conflitos: [{ motivo: 'changed_after', passo: 16 }],
            },
          }
        ),
      });
      expect(wrapper.get('[data-test="titulo"]').text()).toBe(
        'AUTONOMIA_GUIDE.DONE.UNDONE_COUNT'
      );
      expect(wrapper.get('[data-ver-lista]').text()).toBe(
        'AUTONOMIA_GUIDE.DONE.SEE_OTHERS'
      );
      expect(frases(wrapper)).toHaveLength(1);
      expect(frases(wrapper)[0]).toContain('Mudei o time.');
    });

    it('com falha dentro da lista, ela vem primeiro e o botão não promete um número', async () => {
      const wrapper = montar({
        execucao: arrumada(
          [1, 2, 3, 4].map(n => ({ frase: `Falhou ${n}.`, ok: false }))
        ),
      });
      const botao = wrapper.get('[data-ver-lista]');
      expect(botao.text()).toBe('AUTONOMIA_GUIDE.DONE.SEE_LIST');
      await botao.trigger('click');
      expect(
        wrapper.get('[data-test="lista"]').findAll('li')[0].text()
      ).toContain('Falhou 1.');
    });

    it('em "Feito pelo Guia", a data em palavras, as primeiras frases e nenhuma falha', () => {
      const wrapper = montar({
        execucao: arrumada([falhou], { criada_em: new Date().toISOString() }),
        mostrarData: true,
      });
      expect(wrapper.get('[data-test="titulo"]').text()).toBe(
        'AUTONOMIA_GUIDE.DONE.TITLE_COUNT'
      );
      expect(wrapper.get('[data-test="data"]').text()).toContain('Hoje, ');
      expect(wrapper.text()).not.toContain(falhou.frase);
      expect(frases(wrapper)).toHaveLength(2);
    });
  });

  it('o que falhou tem um botão que pede de novo, só onde dá para pedir', async () => {
    expect(montar().find('[data-resolver]').exists()).toBe(false);

    const wrapper = montar({ resolve: true });
    await wrapper.get('[data-resolver]').trigger('click');
    expect(wrapper.emitted('resolver')).toEqual([
      ['AUTONOMIA_GUIDE.DONE.FIX_REQUEST'],
    ]);
  });

  it('nada deu certo: o título não diz que fez', () => {
    const wrapper = montar({
      execucao: execucao({ passos: [{ frase: 'Mudei o time.', ok: false }] }),
    });
    expect(wrapper.get('[data-test="titulo"]').text()).toBe(
      'AUTONOMIA_GUIDE.DONE.TITLE_NONE'
    );
  });

  it('a mensagem mandada mostra o texto, e a longa abre inteira num toque', async () => {
    const passos = [{ frase: 'Escrevi para a Viviane.', ok: true }];
    const curta = montar({
      execucao: execucao({ passos: [{ ...passos[0], texto: 'Oi, Viviane!' }] }),
    });
    expect(curta.get('[data-test="texto"]').text()).toBe('Oi, Viviane!');
    expect(curta.text()).not.toContain('AUTONOMIA_GUIDE.DONE.WHOLE_MESSAGE');

    const altura = vi
      .spyOn(Element.prototype, 'scrollHeight', 'get')
      .mockReturnValue(400);
    const longa = montar({
      execucao: execucao({
        desfazivel: false,
        passos: [{ ...passos[0], texto: 'Oi! '.repeat(100) }],
      }),
    });
    expect(longa.get('[data-test="texto"]').classes()).toContain(
      'line-clamp-6'
    );
    await nextTick();
    await longa.get('button').trigger('click');
    expect(longa.get('[data-test="texto"]').classes()).not.toContain(
      'line-clamp-6'
    );
    altura.mockRestore();
  });
});
