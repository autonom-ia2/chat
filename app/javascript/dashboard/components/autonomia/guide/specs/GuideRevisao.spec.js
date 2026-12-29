import { h } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import AutonomiaGuideAPI from 'dashboard/api/autonomiaGuide';
import GuideRevisao from '../GuideRevisao.vue';
import en from 'dashboard/i18n/locale/en/guia.json';
import ptBR from 'dashboard/i18n/locale/pt_BR/guia.json';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, valores) => (valores ? `${key}:${JSON.stringify(valores)}` : key),
  }),
  // A frase de conclusão: a chave e, em seguida, cada nome do slot em negrito.
  I18nT: {
    props: ['keypath', 'tag', 'scope'],
    setup(props, { slots }) {
      return () =>
        h('p', { 'data-conclusao': '' }, [
          props.keypath,
          ...Object.values(slots).flatMap(slot => slot()),
        ]);
    },
  },
}));
vi.mock('dashboard/api/autonomiaGuide', () => ({
  default: { revisao: vi.fn(), continuarRevisao: vi.fn() },
}));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ({ value: 7 }),
}));
// Quem pode ligar a IA da conta (administrador ou integration_manage).
const ligaAIa = vi.hoisted(() => ({ value: true }));
vi.mock('dashboard/composables/useCanManage', async () => {
  const { computed } = await import('vue');
  return { usePermissionGranted: () => computed(() => ligaAIa.value) };
});
const push = vi.fn();
vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));

// #3158 (B8b) — o cartão da revisão de conversas: andamento, desfecho e os
// motivos agrupados.
const revisao = (extra = {}) => ({
  id: 3,
  status: 'rodando',
  titulo: 'Revisão das notas 1 e 2',
  de: '2026-11-17',
  ate: '2026-11-23',
  total: 214,
  limite: 214,
  lidas: 120,
  falhas: 0,
  faltam: 94,
  motivo: null,
  categorias: [],
  ...extra,
});

const categorias = [
  {
    nome: 'Demora na resposta',
    conversas: [
      { numero: 11, cliente: 'Renata Bastos', motivo: 'Esperou dois dias' },
      { numero: 12, motivo: 'Ninguém respondeu' },
    ],
  },
  {
    nome: 'Cobrança errada',
    conversas: [{ numero: 13, motivo: 'Veio a mais' }],
  },
  { nome: 'Entrega atrasada', conversas: [{ numero: 14, motivo: 'Atrasou' }] },
  { nome: null, outros: true, conversas: [{ numero: 15, motivo: 'Outro' }] },
];

const montar = (props = {}) =>
  mount(GuideRevisao, {
    props: { revisaoId: 3, ...props },
    global: {
      stubs: {
        Spinner: { template: '<span data-spinner />' },
        RouterLink: {
          props: ['to'],
          template: '<a :href="to"><slot /></a>',
        },
        Button: {
          props: ['label', 'isLoading'],
          emits: ['click'],
          template: '<button @click="$emit(\'click\')">{{ label }}</button>',
        },
      },
    },
  });

describe('GuideRevisao', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    vi.useFakeTimers();
  });
  afterEach(() => vi.useRealTimers());

  it('mostra o andamento e volta a buscar enquanto lê', async () => {
    AutonomiaGuideAPI.revisao.mockResolvedValue({ data: revisao() });
    const wrapper = montar();
    await flushPromises();

    expect(wrapper.text()).toContain(
      'AUTONOMIA_GUIDE.REVISAO.LENDO:{"lidas":"120","limite":"214","total":"214"}'
    );
    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.REVISAO.PODE_FECHAR');
    expect(
      wrapper.find('[role="progressbar"]').attributes('aria-valuenow')
    ).toBe('56');
    expect(wrapper.text()).not.toContain('MOTIVOS.TITULO');

    vi.advanceTimersByTime(3000);
    await flushPromises();
    expect(AutonomiaGuideAPI.revisao).toHaveBeenCalledTimes(2);
  });

  it('no fim mostra a conclusão, os motivos e para de buscar', async () => {
    AutonomiaGuideAPI.revisao.mockResolvedValue({
      data: revisao({
        status: 'concluida',
        lidas: 214,
        faltam: 0,
        categorias,
      }),
    });
    const wrapper = montar();
    await flushPromises();

    expect(wrapper.text()).toContain(
      'AUTONOMIA_GUIDE.REVISAO.DESFECHO.CONCLUIDA'
    );
    const conclusao = wrapper.find('[data-conclusao]');
    expect(conclusao.text()).toContain(
      'AUTONOMIA_GUIDE.REVISAO.CONCLUSAO_TRES'
    );
    expect(conclusao.findAll('strong').map(item => item.text())).toEqual([
      'Demora na resposta',
      'Cobrança errada',
      'Entrega atrasada',
    ]);
    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.REVISAO.MOTIVOS.OUTROS');
    expect(wrapper.text()).toContain(
      'AUTONOMIA_GUIDE.REVISAO.DESFECHO.CONCLUIDA:{"count":214}'
    );

    vi.advanceTimersByTime(3000);
    await flushPromises();
    expect(AutonomiaGuideAPI.revisao).toHaveBeenCalledTimes(1);
  });

  // #4082 — a conversa passa a esperar a resposta que o Guia já está escrevendo.
  it('no fim, diz qual resposta do Guia vem aí', async () => {
    AutonomiaGuideAPI.revisao.mockResolvedValueOnce({ data: revisao() });
    AutonomiaGuideAPI.revisao.mockResolvedValue({
      data: revisao({ status: 'concluida', faltam: 0, conclusao: 'p-fim' }),
    });
    const wrapper = montar();
    await flushPromises();
    expect(wrapper.emitted('concluiu')).toBeUndefined();

    vi.advanceTimersByTime(3000);
    await flushPromises();
    expect(wrapper.emitted('concluiu')).toEqual([['p-fim']]);
  });

  // #4082 — a resposta já diz o que mais pesou: o cartão fica com a lista.
  it('quando a resposta do Guia chega, o cartão para de repetir os motivos', async () => {
    AutonomiaGuideAPI.revisao.mockResolvedValue({
      data: revisao({
        status: 'concluida',
        faltam: 0,
        resposta: 'p-fim',
        categorias,
      }),
    });
    const wrapper = montar({ respondidos: ['p-outro'] });
    await flushPromises();
    expect(wrapper.find('[data-conclusao]').exists()).toBe(true);
    expect(wrapper.text()).toContain('MOTIVOS.TITULO');

    await wrapper.setProps({ respondidos: ['p-outro', 'p-fim'] });
    expect(wrapper.find('[data-conclusao]').exists()).toBe(false);
    expect(wrapper.text()).not.toContain('MOTIVOS.TITULO');
    expect(wrapper.text()).toContain('MOTIVOS.TOQUE');
    expect(wrapper.text()).toContain('Demora na resposta');
  });

  it('sem período escolhido, o cabeçalho é só o título', async () => {
    AutonomiaGuideAPI.revisao.mockResolvedValue({
      data: revisao({ de: null, ate: null }),
    });
    const wrapper = montar();
    await flushPromises();

    expect(wrapper.text()).toContain('Revisão das notas 1 e 2');
    expect(wrapper.text()).not.toContain('REVISAO.CABECALHO');
  });

  it('abre as conversas de um motivo, com o link de cada uma', async () => {
    AutonomiaGuideAPI.revisao.mockResolvedValue({
      data: revisao({ status: 'concluida', lidas: 214, faltam: 0, categorias }),
    });
    const wrapper = montar();
    await flushPromises();

    const motivo = wrapper.find('button[aria-expanded="false"]');
    await motivo.trigger('click');

    expect(motivo.attributes('aria-expanded')).toBe('true');
    const links = wrapper.findAll('a');
    expect(links.map(link => link.attributes('href'))).toEqual([
      '/app/accounts/7/conversations/11',
      '/app/accounts/7/conversations/12',
    ]);
    expect(links[0].text()).toContain('Renata Bastos');
    expect(links[0].text()).not.toContain('11');
    expect(links[1].text()).toContain('MOTIVOS.CONVERSA:{"numero":12}');
    expect(wrapper.text()).toContain('Esperou dois dias');
    // Lista curta: está inteira na tela, e tocar no motivo já a fecha.
    expect(wrapper.text()).not.toContain('MOTIVOS.MOSTRANDO');
    expect(wrapper.text()).not.toContain('MOTIVOS.FECHAR');
  });

  it('acima de 300, resume as lidas e oferece ler mais 300', async () => {
    AutonomiaGuideAPI.revisao.mockResolvedValue({
      data: revisao({
        status: 'concluida',
        total: 1200,
        limite: 300,
        lidas: 300,
        faltam: 900,
        categorias,
      }),
    });
    const wrapper = montar();
    await flushPromises();

    expect(wrapper.find('[data-conclusao]').text()).toContain('PARCIAL_TRES');
    const ler = wrapper
      .findAll('button')
      .find(item => item.text().includes('LER_MAIS'));
    expect(ler.text()).toContain('{"count":300}');
    expect(wrapper.text()).toContain('{"faltam":"900","n":"300"}');
  });

  it('acima de 300, oferece ler as que faltam e volta a acompanhar', async () => {
    AutonomiaGuideAPI.revisao.mockResolvedValue({
      data: revisao({
        status: 'concluida',
        total: 386,
        limite: 300,
        lidas: 300,
        faltam: 86,
        categorias,
      }),
    });
    AutonomiaGuideAPI.continuarRevisao.mockResolvedValue({
      data: revisao({ status: 'na_fila', total: 386, limite: 386, lidas: 300 }),
    });
    const wrapper = montar();
    await flushPromises();

    expect(wrapper.text()).toContain(
      'AUTONOMIA_GUIDE.REVISAO.DESFECHO.NO_MAXIMO:{"lidas":"300","lidos":"300","limite":"300","total":"386"}'
    );
    expect(wrapper.find('[data-conclusao]').text()).toContain('PARCIAL_TRES');
    const ler = wrapper
      .findAll('button')
      .find(item => item.text().includes('LER_FALTAM'));
    expect(ler.text()).toContain('{"count":86}');

    await ler.trigger('click');
    await flushPromises();
    expect(AutonomiaGuideAPI.continuarRevisao).toHaveBeenCalledWith(3);
    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.REVISAO.LENDO');
  });

  it('parada e falha sem chave dizem o desfecho', async () => {
    AutonomiaGuideAPI.revisao.mockResolvedValueOnce({
      data: revisao({ status: 'parada', categorias }),
    });
    const parada = montar();
    await flushPromises();
    expect(parada.text()).toContain(
      'AUTONOMIA_GUIDE.REVISAO.DESFECHO.PARADA:{"lidas":"120","lidos":"120","limite":"214","total":"214"}'
    );
    expect(parada.find('[data-conclusao]').exists()).toBe(false);
    // Quem pediu para parar não vê convite a continuar (mockup c2).
    expect(parada.text()).toContain('AUTONOMIA_GUIDE.REVISAO.PARADA_FRASE');
    expect(parada.text()).not.toContain('LER_FALTAM');

    AutonomiaGuideAPI.revisao.mockResolvedValueOnce({
      data: revisao({ status: 'falhou', motivo: 'sem_chave', lidas: 0 }),
    });
    const semChave = montar();
    await flushPromises();
    expect(semChave.text()).toContain(
      'AUTONOMIA_GUIDE.REVISAO.DESFECHO.SEM_CHAVE_ADMIN'
    );
    expect(semChave.text()).not.toContain('LER_FALTAM');
    const abrir = semChave
      .findAll('button')
      .find(item => item.text().includes('ABRIR_IA'));
    await abrir.trigger('click');
    expect(push).toHaveBeenCalledWith(
      expect.objectContaining({
        name: 'settings_applications_integration',
        params: { accountId: 7, integration_id: 'crm_kanban_ai' },
      })
    );
  });

  it('sem chave e sem poder ligar a IA, manda pedir ao administrador', async () => {
    ligaAIa.value = false;
    AutonomiaGuideAPI.revisao.mockResolvedValueOnce({
      data: revisao({ status: 'falhou', motivo: 'sem_chave', lidas: 0 }),
    });
    const wrapper = montar();
    await flushPromises();
    ligaAIa.value = true;

    expect(wrapper.text()).toContain(
      'AUTONOMIA_GUIDE.REVISAO.DESFECHO.SEM_CHAVE'
    );
    expect(wrapper.text()).not.toContain('SEM_CHAVE_ADMIN');
    expect(wrapper.text()).not.toContain('ABRIR_IA');
    expect(wrapper.text()).toContain('CONTINUAR_DE_ONDE_PAROU');
  });

  it('falha nossa no meio: continua de onde parou', async () => {
    AutonomiaGuideAPI.revisao.mockResolvedValue({
      data: revisao({ status: 'falhou', motivo: 'erro', categorias }),
    });
    AutonomiaGuideAPI.continuarRevisao.mockResolvedValue({
      data: revisao({ status: 'na_fila' }),
    });
    const wrapper = montar();
    await flushPromises();

    expect(wrapper.text()).toContain(
      'AUTONOMIA_GUIDE.REVISAO.DESFECHO.FALHOU:'
    );
    await wrapper
      .findAll('button')
      .find(item => item.text().includes('CONTINUAR_DE_ONDE_PAROU'))
      .trigger('click');
    await flushPromises();
    expect(AutonomiaGuideAPI.continuarRevisao).toHaveBeenCalledWith(3);
    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.REVISAO.LENDO');
  });

  it('com conversas que não abriram, diz o que mais pesou e quantas ficaram de fora', async () => {
    AutonomiaGuideAPI.revisao.mockResolvedValue({
      data: revisao({
        status: 'concluida',
        lidas: 210,
        falhas: 4,
        faltam: 0,
        categorias,
      }),
    });
    const wrapper = montar();
    await flushPromises();

    expect(wrapper.find('[data-conclusao]').text()).toContain('CONCLUSAO_TRES');
    expect(wrapper.text()).toContain(
      'AUTONOMIA_GUIDE.REVISAO.CONCLUSAO_PARCIAL:{"count":4,"lidas":210}'
    );
  });

  it('abre as conversas de um motivo aos poucos e fecha a lista', async () => {
    const muitas = Array.from({ length: 25 }, (_, k) => ({
      numero: 100 + k,
      motivo: `m${k}`,
    }));
    AutonomiaGuideAPI.revisao.mockResolvedValue({
      data: revisao({
        status: 'concluida',
        lidas: 214,
        faltam: 0,
        categorias: [{ nome: 'Demora', conversas: muitas }],
      }),
    });
    const wrapper = montar();
    await flushPromises();

    await wrapper.find('button[aria-expanded="false"]').trigger('click');
    expect(wrapper.findAll('a')).toHaveLength(10);
    const verMais = wrapper
      .findAll('button')
      .find(item => item.text().includes('VER_MAIS'));
    expect(verMais.text()).toContain('{"count":15}');

    await verMais.trigger('click');
    expect(wrapper.findAll('a')).toHaveLength(25);
    expect(wrapper.text()).not.toContain('VER_MAIS');

    await wrapper
      .findAll('button')
      .find(item => item.text().includes('MOTIVOS.FECHAR'))
      .trigger('click');
    expect(wrapper.findAll('a')).toHaveLength(0);
  });

  it('para de buscar quando a revisão não existe mais (4xx)', async () => {
    AutonomiaGuideAPI.revisao.mockResolvedValueOnce({ data: revisao() });
    AutonomiaGuideAPI.revisao.mockRejectedValueOnce({
      response: { status: 404 },
    });
    const wrapper = montar();
    await flushPromises();

    vi.advanceTimersByTime(3000);
    await flushPromises();
    vi.advanceTimersByTime(60000);
    await flushPromises();

    expect(AutonomiaGuideAPI.revisao).toHaveBeenCalledTimes(2);
    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.REVISAO.NAO_DISPONIVEL');
    expect(wrapper.text()).not.toContain('TENTAR_DE_NOVO');
    expect(wrapper.text()).not.toContain('AUTONOMIA_GUIDE.REVISAO.LENDO');
  });

  it('com a sessão caída (401), manda recarregar a página', async () => {
    AutonomiaGuideAPI.revisao.mockRejectedValueOnce({
      response: { status: 401 },
    });
    const wrapper = montar();
    await flushPromises();

    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.REVISAO.SESSAO_TERMINOU');
    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.REVISAO.RECARREGAR');
  });

  it('com "espere um pouco" (429), segue buscando', async () => {
    AutonomiaGuideAPI.revisao.mockResolvedValueOnce({ data: revisao() });
    AutonomiaGuideAPI.revisao.mockRejectedValueOnce({
      response: { status: 429 },
    });
    AutonomiaGuideAPI.revisao.mockResolvedValue({ data: revisao() });
    const wrapper = montar();
    await flushPromises();

    vi.advanceTimersByTime(3000);
    await flushPromises();
    vi.advanceTimersByTime(6000);
    await flushPromises();

    expect(AutonomiaGuideAPI.revisao).toHaveBeenCalledTimes(3);
    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.REVISAO.LENDO');
  });

  it('tentar de novo busca uma vez só, sem a espera do erro anterior', async () => {
    AutonomiaGuideAPI.revisao.mockRejectedValueOnce({
      response: { status: 500 },
    });
    AutonomiaGuideAPI.revisao.mockResolvedValue({
      data: revisao({ status: 'concluida', lidas: 214, faltam: 0 }),
    });
    const wrapper = montar();
    await flushPromises();

    const tentar = wrapper
      .findAll('button')
      .find(item => item.text().includes('TENTAR_DE_NOVO'));
    await tentar.trigger('click');
    await flushPromises();
    vi.advanceTimersByTime(60000);
    await flushPromises();

    expect(AutonomiaGuideAPI.revisao).toHaveBeenCalledTimes(2);
    expect(wrapper.text()).toContain('DESFECHO.CONCLUIDA');
  });

  it('com erro do servidor, tenta de novo cada vez mais devagar', async () => {
    AutonomiaGuideAPI.revisao.mockResolvedValueOnce({ data: revisao() });
    AutonomiaGuideAPI.revisao.mockRejectedValue({ response: { status: 500 } });
    montar();
    await flushPromises();

    vi.advanceTimersByTime(3000);
    await flushPromises();
    expect(AutonomiaGuideAPI.revisao).toHaveBeenCalledTimes(2);

    vi.advanceTimersByTime(3000);
    await flushPromises();
    expect(AutonomiaGuideAPI.revisao).toHaveBeenCalledTimes(2);

    vi.advanceTimersByTime(3000);
    await flushPromises();
    expect(AutonomiaGuideAPI.revisao).toHaveBeenCalledTimes(3);
  });

  it('com três falhas seguidas, avisa que o número está parado e segue tentando', async () => {
    AutonomiaGuideAPI.revisao.mockResolvedValueOnce({ data: revisao() });
    AutonomiaGuideAPI.revisao.mockRejectedValue({ response: { status: 503 } });
    const wrapper = montar();
    await flushPromises();

    // Cada nova busca só é marcada depois da anterior falhar: 3 s, 6 s, 12 s.
    // eslint-disable-next-line no-restricted-syntax
    for (const espera of [3000, 6000, 12000]) {
      vi.advanceTimersByTime(espera);
      // eslint-disable-next-line no-await-in-loop
      await flushPromises();
    }

    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.REVISAO.DESATUALIZADA');
    expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.REVISAO.LENDO');
  });

  it('agentes desligados na conta: diz o porquê, sem botão de continuar', async () => {
    AutonomiaGuideAPI.revisao.mockResolvedValue({
      data: revisao({ status: 'falhou', motivo: 'desligada', categorias }),
    });
    const wrapper = montar();
    await flushPromises();

    expect(wrapper.text()).toContain('DESFECHO.DESLIGADA');
    expect(wrapper.text()).not.toContain('CONTINUAR_DE_ONDE_PAROU');
  });

  it('o motivo aberto continua aberto quando a ordem muda enquanto lê', async () => {
    AutonomiaGuideAPI.revisao.mockResolvedValueOnce({
      data: revisao({ categorias: categorias.slice(0, 2) }),
    });
    AutonomiaGuideAPI.revisao.mockResolvedValue({
      data: revisao({
        categorias: [categorias[1], categorias[0]].map((c, i) =>
          i === 0
            ? {
                ...c,
                conversas: [...c.conversas, ...c.conversas, ...c.conversas],
              }
            : c
        ),
      }),
    });
    const wrapper = montar();
    await flushPromises();

    await wrapper.findAll('button[aria-expanded]')[0].trigger('click');
    vi.advanceTimersByTime(3000);
    await flushPromises();

    const aberto = wrapper.find('button[aria-expanded="true"]');
    expect(aberto.text()).toContain('Demora na resposta');
  });

  it('tem os textos em inglês e em português', () => {
    ['CABECALHO', 'LENDO', 'PODE_FECHAR', 'LER_FALTAM'].forEach(chave => {
      expect(en.AUTONOMIA_GUIDE.REVISAO[chave]).toBeTruthy();
      expect(ptBR.AUTONOMIA_GUIDE.REVISAO[chave]).toBeTruthy();
    });
    expect(ptBR.AUTONOMIA_GUIDE.REVISAO.MOTIVOS.TOQUE).toBe(
      'Abra um motivo para ver as conversas.'
    );
  });
});
