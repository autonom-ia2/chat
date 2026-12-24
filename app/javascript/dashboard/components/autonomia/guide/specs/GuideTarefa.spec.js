import { ref } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import AutonomiaGuideAPI from 'dashboard/api/autonomiaGuide';
import GuideTarefa from '../GuideTarefa.vue';
import { aoMudarConta } from '../contaMudou';
import en from 'dashboard/i18n/locale/en/guia.json';
import ptBR from 'dashboard/i18n/locale/pt_BR/guia.json';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, valores) => (valores ? `${key}:${JSON.stringify(valores)}` : key),
    te: key =>
      key.includes('SKIP.nao_encontrado') || key.includes('TABLES.contacts'),
    locale: ref('pt_BR'),
  }),
}));
const levar = vi.fn();
vi.mock('dashboard/composables/useLevarAteLa', () => ({
  useLevarAteLa: () => ({
    destino: rota => (rota === 'tela_fechada' ? null : { name: rota }),
    levar,
  }),
}));
vi.mock('dashboard/api/autonomiaGuide', () => ({
  default: { tarefa: vi.fn(), comandarTarefa: vi.fn() },
}));

// #936 — o cartão da tarefa longa: amostra, pausa de segurança, andamento e
// relatório, cada um com uma ação principal.
const tarefa = (extra = {}) => ({
  id: 9,
  status: 'amostra_pronta',
  descricao: 'Arrumar o nome dos contatos',
  total: 512,
  feitos: 0,
  falhas: 0,
  pulados: 0,
  lotes: 0,
  amostra: [
    {
      ref: 'ANA SILVA',
      antes: { name: 'ANA SILVA' },
      depois: { name: 'Ana Silva' },
    },
    { ref: 'BRUNO', pulado: 'nao_encontrado' },
  ],
  canario: {},
  nao_feitos: [],
  custo_estimado: 0.42,
  tempo_estimado: 600,
  jev_estimado: 0,
  desfazivel: false,
  desfazer_ate: null,
  ...extra,
});

const montar = props =>
  mount(GuideTarefa, {
    props: { tarefaId: 9, ...props },
    global: {
      mocks: {
        $t: (key, valores) =>
          valores ? `${key}:${JSON.stringify(valores)}` : key,
      },
      stubs: {
        Banner: { template: '<div data-banner><slot /></div>' },
        Button: {
          props: ['label', 'isLoading'],
          emits: ['click'],
          template: '<button @click="$emit(\'click\')">{{ label }}</button>',
        },
      },
    },
  });

const botao = (wrapper, chave) =>
  wrapper.findAll('button').find(item => item.text() === chave);

describe('GuideTarefa', () => {
  beforeEach(() => vi.clearAllMocks());

  it('mostra que está carregando e depois a amostra', async () => {
    AutonomiaGuideAPI.tarefa.mockResolvedValue({ data: tarefa() });
    const wrapper = montar();

    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.TASK.LOADING');
    await flushPromises();

    expect(AutonomiaGuideAPI.tarefa).toHaveBeenCalledWith(9);
    expect(wrapper.text()).toContain('ANA SILVA');
    expect(wrapper.text()).toContain('Ana Silva');
    expect(wrapper.find('.line-through').text()).toContain('ANA SILVA');
    expect(wrapper.text()).toContain(
      '"motivo":"AUTONOMIA_GUIDE.TASK.SKIP.nao_encontrado"'
    );
    // Custo e tempo saem juntos, numa frase traduzida só.
    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.TASK.COST_AND_TIME:');
    expect(wrapper.text()).toContain(
      'AUTONOMIA_GUIDE.TASK.TIME:{\\"minutos\\":10}'
    );
  });

  it('diz o que fazer quando não carrega, e tenta de novo', async () => {
    AutonomiaGuideAPI.tarefa.mockRejectedValueOnce(new Error('rede'));
    const wrapper = montar();
    await flushPromises();

    expect(wrapper.find('[role="alert"]').text()).toContain(
      'AUTONOMIA_GUIDE.TASK.LOAD_FAILED'
    );

    AutonomiaGuideAPI.tarefa.mockResolvedValue({ data: tarefa() });
    await botao(wrapper, 'AUTONOMIA_GUIDE.TASK.RETRY').trigger('click');
    await flushPromises();
    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.TASK.START');
  });

  it('avisa quando não há exemplo na amostra', () => {
    const wrapper = montar({ inicial: tarefa({ amostra: [] }) });

    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.TASK.SAMPLE_EMPTY');
  });

  it('Começar chama o servidor e passa a mostrar o andamento', async () => {
    AutonomiaGuideAPI.comandarTarefa.mockResolvedValue({
      data: tarefa({ status: 'na_fila' }),
    });
    AutonomiaGuideAPI.tarefa.mockResolvedValue({
      data: tarefa({ status: 'rodando', feitos: 120 }),
    });
    const wrapper = montar({ inicial: tarefa() });

    await botao(wrapper, 'AUTONOMIA_GUIDE.TASK.START').trigger('click');
    await flushPromises();

    expect(AutonomiaGuideAPI.comandarTarefa).toHaveBeenCalledWith(9, 'comecar');
    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.TASK.QUEUED');
    wrapper.unmount();
  });

  it('na pausa de segurança mostra o que mudou e Seguir', async () => {
    AutonomiaGuideAPI.comandarTarefa.mockResolvedValue({
      data: tarefa({ status: 'na_fila' }),
    });
    const wrapper = montar({
      inicial: tarefa({
        status: 'aguardando_ok_canario',
        feitos: 25,
        canario: {
          tabelas: { contacts: 25 },
          jobs: { EventDispatcherJob: 25, WebhookJob: 1 },
          itens: 25,
        },
      }),
    });

    expect(wrapper.find('[data-banner]').text()).toContain('{"n":25}');
    expect(wrapper.text()).toContain(
      'AUTONOMIA_GUIDE.TASK.CHECK_TABLE:{"n":25,"nome":"AUTONOMIA_GUIDE.TASK.TABLES.contacts"}'
    );
    expect(wrapper.text()).toContain(
      'AUTONOMIA_GUIDE.TASK.CHECK_JOBS:{"n":26}'
    );

    await botao(wrapper, 'AUTONOMIA_GUIDE.TASK.CONTINUE').trigger('click');
    await flushPromises();
    expect(AutonomiaGuideAPI.comandarTarefa).toHaveBeenCalledWith(9, 'seguir');
    wrapper.unmount();
  });

  // Sobrevive a fechar e reabrir: o cartão busca de novo pelo id e continua de onde está.
  it('mostra "120 de 512" ao reabrir, com Pausar, e acompanha o andamento', async () => {
    vi.useFakeTimers();
    AutonomiaGuideAPI.tarefa
      .mockResolvedValueOnce({
        data: tarefa({ status: 'rodando', feitos: 120 }),
      })
      .mockResolvedValue({ data: tarefa({ status: 'rodando', feitos: 145 }) });
    const wrapper = montar();
    await flushPromises();

    expect(wrapper.text()).toContain(
      'AUTONOMIA_GUIDE.TASK.PROGRESS:{"feitos":120,"total":512}'
    );
    expect(
      wrapper.find('[role="progressbar"]').attributes('aria-valuenow')
    ).toBe('23');

    await vi.advanceTimersByTimeAsync(3000);
    expect(wrapper.text()).toContain('{"feitos":145,"total":512}');

    AutonomiaGuideAPI.comandarTarefa.mockResolvedValue({
      data: tarefa({ status: 'pausada', feitos: 145, motivo: 'Você pausou.' }),
    });
    await botao(wrapper, 'AUTONOMIA_GUIDE.TASK.PAUSE').trigger('click');
    await flushPromises();
    expect(AutonomiaGuideAPI.comandarTarefa).toHaveBeenCalledWith(9, 'pausar');
    expect(wrapper.text()).toContain('Você pausou.');
    wrapper.unmount();
    vi.useRealTimers();
  });

  it.each([
    ['pausada', 1],
    ['aguardando_ok_canario', 1],
    ['rodando', undefined],
    ['concluida', undefined],
  ])('em %s, avisa a conversa só se espera um toque', async (status, vezes) => {
    AutonomiaGuideAPI.tarefa.mockResolvedValue({ data: tarefa({ status }) });
    const wrapper = montar();
    await flushPromises();
    expect(wrapper.emitted('esperaResposta')?.length).toBe(vezes);
    wrapper.unmount();
  });

  // #4084 — a tela relê só o que a tarefa mudou, e só quando ela para.
  it.each([
    ['termina', 'rodando', 'concluida', null],
    ['para na pausa de segurança', 'rodando', 'aguardando_ok_canario', null],
    ['é pausada', 'rodando', 'pausada', 'PAUSE'],
    ['é cancelada', 'na_fila', 'cancelada', 'CANCEL'],
    ['é desfeita', 'desfazendo', 'desfeita', null],
  ])('quando %s, avisa a ação que rodou', async (_, de, para, comando) => {
    vi.useFakeTimers();
    const avisos = [];
    const parar = aoMudarConta(acoes => avisos.push(acoes));
    const com = status => ({
      data: tarefa({ status, acao: 'PATCH contacts/:id' }),
    });
    AutonomiaGuideAPI.tarefa.mockResolvedValue(com(de));
    AutonomiaGuideAPI.comandarTarefa.mockResolvedValue(com(para));
    const wrapper = montar();
    await flushPromises();
    await vi.advanceTimersByTimeAsync(3000);
    expect(avisos).toEqual([]);

    if (comando)
      await botao(wrapper, `AUTONOMIA_GUIDE.TASK.${comando}`).trigger('click');
    else AutonomiaGuideAPI.tarefa.mockResolvedValue(com(para));
    await vi.advanceTimersByTimeAsync(3000);
    expect(avisos).toEqual([['PATCH contacts/:id']]);
    parar();
    wrapper.unmount();
    vi.useRealTimers();
  });

  it('no relatório agrupa o que não foi feito e oferece Desfazer tudo com prazo', async () => {
    AutonomiaGuideAPI.comandarTarefa.mockResolvedValue({
      data: tarefa({ status: 'desfazendo', lotes: 3 }),
    });
    AutonomiaGuideAPI.tarefa.mockResolvedValue({
      data: tarefa({ status: 'desfazendo', lotes: 3 }),
    });
    const wrapper = montar({
      inicial: tarefa({
        status: 'concluida',
        feitos: 500,
        lotes: 21,
        nao_feitos: [{ status: 'pulado', motivo: 'nao_encontrado', total: 12 }],
        desfazivel: true,
        desfazer_ate: '2026-10-09T18:00:00Z',
      }),
    });

    expect(wrapper.text()).toContain(
      'AUTONOMIA_GUIDE.TASK.DONE_COUNT:{"n":500,"total":512}'
    );
    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.TASK.NOT_DONE.pulado');
    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.DONE.UNTIL');

    await botao(wrapper, 'AUTONOMIA_GUIDE.TASK.UNDO_ALL').trigger('click');
    await flushPromises();
    expect(AutonomiaGuideAPI.comandarTarefa).toHaveBeenCalledWith(
      9,
      'desfazer'
    );
    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.TASK.UNDOING');
    wrapper.unmount();
  });

  // #4083 — o que não se sabe se foi feito não aparece como falha.
  // Na pausa também: a pessoa confere antes de retomar.
  it.each(['concluida', 'pausada'])(
    'mostra o que precisa ser conferido sem dizer que falhou, com o botão até lá (%s)',
    async status => {
      const wrapper = montar({
        inicial: tarefa({
          status,
          feitos: 9,
          total: 40,
          falhas: 1,
          nao_feitos: [
            {
              status: 'conferir',
              motivo: 'Não deu para saber',
              total: 2,
              telas: [
                {
                  route_name: 'crm_kanban_index',
                  params: {},
                  query: { card_id: '7' },
                  botao: 'Ver o card de Rita',
                },
                { route_name: 'tela_fechada', params: {}, botao: 'Ver outra' },
              ],
            },
          ],
        }),
      });

      expect(wrapper.text()).toContain('Não deu para saber');
      expect(wrapper.text()).not.toContain('AUTONOMIA_GUIDE.DONE.STEP_FAILED');
      expect(wrapper.text()).not.toContain('Ver outra');
      expect(
        Boolean(botao(wrapper, 'AUTONOMIA_GUIDE.TASK.RESUME_OTHERS'))
      ).toBe(status === 'pausada');
      await botao(wrapper, 'Ver o card de Rita').trigger('click');
      expect(levar).toHaveBeenCalledWith({
        rota: 'crm_kanban_index',
        params: {},
        query: { card_id: '7' },
      });
      wrapper.unmount();
    }
  );

  it('mostra o motivo do servidor quando o comando é recusado', async () => {
    AutonomiaGuideAPI.comandarTarefa.mockRejectedValue({
      response: { data: { error: 'Esta tarefa não pode fazer isso agora.' } },
    });
    const wrapper = montar({ inicial: tarefa() });

    await botao(wrapper, 'AUTONOMIA_GUIDE.TASK.START').trigger('click');
    await flushPromises();

    expect(wrapper.find('[role="alert"]').text()).toContain(
      'Esta tarefa não pode fazer isso agora.'
    );
  });

  it('tem os textos em inglês e em português', () => {
    const chaves = objeto =>
      Object.entries(objeto).flatMap(([chave, valor]) =>
        typeof valor === 'object'
          ? chaves(valor).map(sub => `${chave}.${sub}`)
          : [chave]
      );

    expect(chaves(ptBR.AUTONOMIA_GUIDE.TASK).sort()).toEqual(
      chaves(en.AUTONOMIA_GUIDE.TASK).sort()
    );
  });
});
