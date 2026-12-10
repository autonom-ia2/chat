import { mount, flushPromises } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import PaginaBlocos from '../../components/pagina/PaginaBlocos.vue';
import {
  diasDaEquipe,
  horarioParaOServidor,
} from '../../utils/horarioDaEquipe';

// #1253 — linha "Marca reuniões" do resumo: frase do estado com a página salva, "Alterar" só para
// quem gerencia, e nada sem a agenda nova na conta, na cotação ou quando a API de páginas falha.
const conta = vi.hoisted(() => ({
  agendaNova: true,
  podeAbrirAgendamento: true,
  podeAbrirCotacao: true,
  atendimento: false,
}));
vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  const getters = {
    getCurrentAccountId: 1,
    'accounts/getAccount': () => ({
      features: {
        crm_booking_v2: conta.agendaNova,
        agentes_enviar_local_e_contato: conta.atendimento,
      },
    }),
  };
  return {
    useMapGetter: nome => computed(() => getters[nome]),
    useStore: () => ({ dispatch: vi.fn() }),
  };
});
vi.mock('vue-router', () => ({
  useRouter: () => ({ resolve: rota => ({ href: `/app/${rota.name}` }) }),
}));
vi.mock('../../composables/usePermissoesDaJornada', async () => {
  const { computed } = await import('vue');
  return {
    usePermissoesDaJornada: () => ({
      podeEscolherQuemRecebe: computed(() => false),
      podeAbrirAgendamento: computed(() => conta.podeAbrirAgendamento),
      podeAbrirCotacao: computed(() => conta.podeAbrirCotacao),
      crmLigado: computed(() => false),
    }),
  };
});
const paginasApi = vi.hoisted(() => ({ get: vi.fn() }));
vi.mock('dashboard/api/crmBookingPages', () => ({ default: paginasApi }));

withFullI18n();

const PAGINAS = [
  { id: 3, title: 'Visita', enabled: true },
  { id: 5, title: 'Conversa', enabled: false },
  {
    id: 6,
    title: 'Plantão',
    enabled: true,
    assignment_mode: 'per_agent',
    links: [],
  },
  { id: 8, title: 'Retorno', enabled: true, ai_status: 'sem_responsavel' },
  {
    id: 9,
    title: 'Consulta',
    enabled: true,
    assignment_mode: 'fixed',
    attention: false,
    paused_people: [{ id: 1, name: 'Rita' }],
  },
  { id: 10, title: 'Plantão novo', enabled: true, ai_status: 'agenda_pausada' },
];

const montar = async ({ agente = {}, ...props } = {}) => {
  const wrapper = mount(PaginaBlocos, {
    props: {
      agente: { id: 7, name: 'Bia', config: {}, ...agente },
      nome: 'Bia',
      podeGerenciar: true,
      ...props,
    },
  });
  await flushPromises();
  return wrapper;
};

describe('PaginaBlocos · Marca reuniões', () => {
  beforeEach(() => {
    conta.agendaNova = true;
    conta.podeAbrirAgendamento = true;
    window.globalConfig = { CRM_CALENDAR_MEETINGS_ENABLED: 'true' };
    paginasApi.get.mockReset();
    paginasApi.get.mockResolvedValue({ data: { payload: PAGINAS } });
  });
  afterEach(() => {
    delete window.globalConfig;
  });

  it('says the agent does not book, and opens the drawer from "Change"', async () => {
    const wrapper = await montar();
    const linha = wrapper.find('[data-linha="agenda"]');
    expect(linha.find('h3').text()).toBe('Books meetings');
    expect(linha.text()).toContain("Bia doesn't book meetings.");
    expect(linha.find('.i-lucide-calendar-check').exists()).toBe(true);
    const alterar = wrapper.find('[data-alterar="agenda"]');
    expect(alterar.attributes('aria-label')).toBe(
      'Change how meetings are booked'
    );
    await alterar.trigger('click');
    expect(wrapper.emitted('abrir')).toEqual([['agenda']]);
  });

  // #1181 (item A) — a linha diz o estado real da página salva.
  const linha = wrapper => wrapper.find('[data-linha="agenda"]');

  it('names the active saved page, read as a number, without an alert', async () => {
    const wrapper = await montar({
      agente: { config: { booking_page_id: '3' } },
    });
    expect(linha(wrapper).text()).toContain(
      'Bia offers times from the page Visita.'
    );
    expect(linha(wrapper).find('.i-lucide-triangle-alert').exists()).toBe(
      false
    );
  });

  it('says a paused page will not offer times, in amber with an icon and the pages link', async () => {
    const wrapper = await montar({
      agente: { config: { booking_page_id: 5 } },
    });
    const estado = linha(wrapper).find('[data-estado-agenda="pausada"]');
    expect(estado.text()).toContain(
      'The page Conversa is paused. Bia will pass the conversation to the team until you turn the page back on.'
    );
    expect(estado.find('p').classes()).toContain('text-n-amber-11');
    expect(estado.find('.i-lucide-triangle-alert').exists()).toBe(true);
    const link = estado.find('[data-abrir-paginas]');
    expect(link.attributes('href')).toBe('/app/settings_booking');
    expect(link.text()).toContain('Open booking pages');
  });

  it('hides the pages link from who cannot open the booking pages', async () => {
    conta.podeAbrirAgendamento = false;
    const wrapper = await montar({
      agente: { config: { booking_page_id: 5 } },
    });
    expect(linha(wrapper).find('[data-estado-agenda="pausada"]').exists()).toBe(
      true
    );
    expect(linha(wrapper).find('[data-abrir-paginas]').exists()).toBe(false);
  });

  it.each([
    ['a per-person page with no active link (list of today)', 6, 'Plantão'],
    ['the server ai_status sem_responsavel', 8, 'Retorno'],
  ])('says nobody takes meetings for %s', async (_caso, id, titulo) => {
    const wrapper = await montar({
      agente: { config: { booking_page_id: id } },
    });
    expect(linha(wrapper).text()).toContain(
      `Nobody takes meetings on the page ${titulo}. Bia will pass the conversation to the team.`
    );
    expect(linha(wrapper).find('[data-abrir-paginas]').exists()).toBe(true);
  });

  it.each([
    ['the single host paused own hours (list of today)', 9, 'Consulta'],
    ['the server ai_status agenda_pausada', 10, 'Plantão novo'],
  ])(
    'says the host calendar is paused for %s, with the pages link',
    async (_caso, id, titulo) => {
      const wrapper = await montar({
        agente: { config: { booking_page_id: id } },
      });
      const estado = linha(wrapper).find(
        '[data-estado-agenda="agenda_pausada"]'
      );
      expect(estado.text()).toContain(
        `The calendar of who takes meetings on the page ${titulo} is paused. Bia will pass the conversation to the team until the hours are resumed.`
      );
      expect(estado.find('p').classes()).toContain('text-n-amber-11');
      expect(estado.find('.i-lucide-triangle-alert').exists()).toBe(true);
      expect(estado.find('[data-abrir-paginas]').exists()).toBe(true);
    }
  );

  it('says a deleted page no longer exists, never "does not book"', async () => {
    const wrapper = await montar({
      agente: { config: { booking_page_id: 99 } },
    });
    const texto = linha(wrapper).text();
    expect(texto).toContain(
      "The chosen page no longer exists. Choose another one or choose Don't book."
    );
    expect(texto).not.toContain("doesn't book");
  });

  // P3 (b) — quem só vê lê o efeito, sem frase de ação.
  it('gives view-only seats the state without "Change" and without action wording', async () => {
    const pausada = await montar({
      podeGerenciar: false,
      agente: { config: { booking_page_id: 5 } },
    });
    expect(linha(pausada).text()).toContain(
      'The page Conversa is paused. Bia will pass the conversation to the team.'
    );
    expect(linha(pausada).text()).not.toContain('turn the page back on');
    expect(pausada.find('[data-alterar="agenda"]').exists()).toBe(false);

    const apagada = await montar({
      podeGerenciar: false,
      agente: { config: { booking_page_id: 99 } },
    });
    expect(linha(apagada).text()).toContain(
      'The chosen page no longer exists. Bia will pass the conversation to the team.'
    );
    expect(linha(apagada).text()).not.toContain('Choose');
  });

  // #3504: a Lia marca reuniões como os outros agentes.
  it('shows the line, and reads the pages, for the quoting agent too', async () => {
    const wrapper = await montar({ cotacao: true });
    expect(wrapper.find('[data-linha="agenda"]').exists()).toBe(true);
    expect(paginasApi.get).toHaveBeenCalled();
  });

  it('shows nothing new with the account flag off', async () => {
    conta.agendaNova = false;
    const wrapper = await montar();
    expect(wrapper.find('[data-linha="agenda"]').exists()).toBe(false);
    expect(paginasApi.get).not.toHaveBeenCalled();
  });

  it('hides the line when the pages API answers an error', async () => {
    paginasApi.get.mockRejectedValue(new Error('403'));
    const wrapper = await montar();
    expect(wrapper.find('[data-linha="agenda"]').exists()).toBe(false);
  });
});

// #1433 ("a, para todos os agentes"): o resumo "Onde e quando responde" mostra também as outras caixas em que
// o agente recebe quando alguém passa.
describe('PaginaBlocos · Também recebe', () => {
  beforeEach(() => {
    conta.agendaNova = false;
    paginasApi.get.mockReset();
    paginasApi.get.mockResolvedValue({ data: { payload: [] } });
  });

  it('lists the other inboxes under "Onde e quando responde"', async () => {
    const wrapper = await montar({
      temCanal: true,
      textoOnde: 'No WhatsApp Vendas, sempre.',
      tambemRecebe: ['WhatsApp Recepção', 'WhatsApp Suporte'],
    });
    const linha = wrapper.get('[data-linha="onde"]');
    expect(linha.text()).toContain('No WhatsApp Vendas, sempre.');
    expect(linha.get('[data-tambem-recebe]').text()).toContain(
      'WhatsApp Recepção, WhatsApp Suporte'
    );
  });

  it('says nothing more when the agent receives on no other inbox (no regression)', async () => {
    const wrapper = await montar({
      temCanal: true,
      textoOnde: 'No X, sempre.',
    });
    expect(wrapper.find('[data-tambem-recebe]').exists()).toBe(false);
  });
});

// #1720 — o resumo "Onde e quando responde" é uma linha só (a mesma do herói, utils/resumoOnde).
describe('PaginaBlocos · resumo de onde atende (Fase 2)', () => {
  beforeEach(() => {
    conta.agendaNova = false;
    paginasApi.get.mockReset();
    paginasApi.get.mockResolvedValue({ data: { payload: [] } });
  });

  it('shows the one-line summary and "Alterar" for an agent that only receives', async () => {
    const wrapper = await montar({
      fase2: true,
      temCanal: false,
      textoOnde:
        'Recebe no 5511944547873 quando alguém passar a conversa · sempre',
      tambemRecebe: ['5511944547873'],
    });
    const linha = wrapper.get('[data-linha="onde"]');
    expect(linha.get('[data-resumo-onde]').text()).toBe(
      'Recebe no 5511944547873 quando alguém passar a conversa · sempre'
    );
    expect(linha.find('[data-alterar="onde"]').exists()).toBe(true);
    expect(linha.find('[data-escolher-canal]').exists()).toBe(false);
  });

  it('offers to choose a channel when it answers nowhere', async () => {
    const wrapper = await montar({
      fase2: true,
      temCanal: false,
      textoOnde: 'Não atende em lugar nenhum.',
    });
    const linha = wrapper.get('[data-linha="onde"]');
    expect(linha.text()).toContain('Não atende em lugar nenhum.');
    expect(linha.find('[data-escolher-canal]').exists()).toBe(true);
  });

  it('no longer has "Onde {nome} trabalha"', async () => {
    const wrapper = await montar({
      fase2: true,
      temCanal: true,
      textoOnde: 'x',
    });
    expect(wrapper.find('[data-linha="onde-trabalha"]').exists()).toBe(false);
  });
});

// #1479 / #2723 — o bloco "Endereço e telefone": só com a flag E a Fase 2, e nunca na cotação, no agente interno
// (copiloto) nem no ajudante. Telefone que não formata aparece cru, nunca como "ainda não tem telefone".
describe('PaginaBlocos · Endereço e telefone', () => {
  const COM_DADOS = {
    config: {
      atendimento: {
        endereco: 'Rua das Flores, 120',
        telefone: '+5511940001234',
      },
    },
  };
  const linha = wrapper => wrapper.find('[data-linha="atendimento"]');

  beforeEach(() => {
    conta.atendimento = true;
    conta.agendaNova = false;
    paginasApi.get.mockReset();
    paginasApi.get.mockResolvedValue({ data: { payload: [] } });
  });

  afterEach(() => {
    conta.atendimento = false;
    conta.agendaNova = true;
  });

  it('aparece com a flag e a Fase 2, com o endereço e o telefone', async () => {
    const wrapper = await montar({ agente: COM_DADOS, fase2: true });

    expect(linha(wrapper).exists()).toBe(true);
    expect(wrapper.find('[data-resumo-endereco]').text()).toContain(
      'Rua das Flores, 120'
    );
    expect(wrapper.find('[data-resumo-telefone]').exists()).toBe(true);
  });

  it('não aparece com a flag desligada', async () => {
    conta.atendimento = false;
    const wrapper = await montar({ agente: COM_DADOS, fase2: true });
    expect(linha(wrapper).exists()).toBe(false);
  });

  it('não aparece sem a Fase 2', async () => {
    const wrapper = await montar({ agente: COM_DADOS, fase2: false });
    expect(linha(wrapper).exists()).toBe(false);
  });

  // #3504: a Lia manda o endereço e o telefone ao cliente como os outros agentes.
  it('aparece na cotação', async () => {
    const wrapper = await montar({
      agente: COM_DADOS,
      fase2: true,
      cotacao: true,
    });
    expect(linha(wrapper).exists()).toBe(true);
  });

  it('não aparece no agente interno nem no ajudante', async () => {
    const interno = await montar({
      agente: COM_DADOS,
      fase2: true,
      interno: true,
    });
    expect(linha(interno).exists()).toBe(false);

    const ajudante = await montar({
      agente: COM_DADOS,
      fase2: true,
      ajuda: { principais: [{ id: 1, name: 'Ana' }], quando: 'Sempre' },
    });
    expect(linha(ajudante).exists()).toBe(false);
  });

  it('telefone gravado que não formata aparece cru', async () => {
    const wrapper = await montar({
      agente: {
        config: { atendimento: { endereco: '', telefone: '+999123' } },
      },
      fase2: true,
    });

    expect(wrapper.find('[data-resumo-telefone]').text()).toContain('+999123');
    expect(wrapper.find('[data-atendimento-vazio]').exists()).toBe(false);
  });
});

// #3505 — o contratado tem a página dos outros agentes: "Nome e jeito de falar" com o nome, a corretora e o jeito; a
// agenda e "Endereço e telefone" como no agente comum; a base oficial travada; o horário da equipe em "Quando passa".
describe('PaginaBlocos · agente contratado (#3505)', () => {
  const contratado = (dados = {}, modelo = 'seguro_viagem_universal') => ({
    agent_type: 'sdr',
    contratado: {
      modelo,
      nome_agente: 'Bia',
      nome_corretora: 'Corretora Exemplo',
      sobre_corretora: 'Seguro viagem com 10% de desconto em dezembro.',
      acesso: null,
      ...dados,
    },
  });
  const montarContratado = (agente = contratado(), props = {}) =>
    montar({ agente, contratado: true, ...props });

  beforeEach(() => {
    conta.agendaNova = true;
    conta.atendimento = true;
    window.globalConfig = { CRM_CALENDAR_MEETINGS_ENABLED: 'true' };
    paginasApi.get.mockReset();
    paginasApi.get.mockResolvedValue({ data: { payload: PAGINAS } });
  });
  afterEach(() => {
    conta.atendimento = false;
    delete window.globalConfig;
  });

  it('shows the name, the brokerage and the way of serving, and opens its drawer', async () => {
    const wrapper = await montarContratado();
    const linha = wrapper.get('[data-linha="jeito"]');

    expect(linha.text()).toContain('Named Bia. Brokerage: Corretora Exemplo.');
    expect(linha.get('[data-resumo-jeito]').text()).toContain('Consultative');
    expect(linha.get('[data-resumo-sobre]').text()).toContain(
      '10% de desconto'
    );
    expect(wrapper.find('[data-alterar="jeito"]').exists()).toBe(false);
    await wrapper.get('[data-alterar="falar"]').trigger('click');
    expect(wrapper.emitted('alterarContratado')).toEqual([['falar']]);
  });

  it('says it knows the official material, not what was told in a chat', async () => {
    const wrapper = await montarContratado();
    expect(wrapper.get('[data-linha="sabe"]').text()).toContain(
      'Bia knows the official insurance rules'
    );
    // O material do contratado é só de ler: "Ver", mesmo para quem gerencia.
    expect(wrapper.get('[data-alterar="sabe"]').text()).toBe('View');
  });

  it('says what is missing when there is no text about the brokerage', async () => {
    const wrapper = await montarContratado(
      contratado({ sobre_corretora: '', comportamento: 'objetivo' })
    );
    expect(wrapper.get('[data-resumo-jeito]').text()).toContain('Objective');
    const sobre = wrapper.get('[data-resumo-sobre]');
    expect(sobre.text()).toContain('No text about the brokerage yet.');
    // O aviso do que falta não é cortado.
    expect(sobre.classes()).not.toContain('line-clamp-2');
  });

  it('shows the official base of each model, locked', async () => {
    const universal = await montarContratado();
    const base = universal.get('[data-linha="base-oficial"]');
    expect(base.text()).toContain('Official from Universal');
    expect(base.find('button').exists()).toBe(false);

    const justos = await montarContratado(contratado({}, 'seguro_auto_justos'));
    expect(justos.get('[data-linha="base-oficial"]').text()).toContain(
      'Official from Justos'
    );
  });

  it('books meetings and shows address and phone like any agent', async () => {
    const wrapper = await montarContratado(
      {
        ...contratado(),
        config: { atendimento: { endereco: 'Rua das Flores, 120' } },
      },
      { fase2: true }
    );
    expect(wrapper.find('[data-linha="agenda"]').exists()).toBe(true);
    expect(wrapper.find('[data-linha="atendimento"]').exists()).toBe(true);
    expect(wrapper.get('[data-resumo-endereco]').text()).toContain(
      'Rua das Flores, 120'
    );
  });

  it('shows the team hours in "Quando passa", or "not set" with "Informar"', async () => {
    const sem = await montarContratado();
    const linha = sem.get('[data-bloco="passa"] [data-horario-da-equipe]');
    expect(linha.text()).toContain('Not set');
    const informar = sem.get('[data-alterar-horario]');
    expect(informar.text()).toContain('Set');
    await informar.trigger('click');
    expect(sem.emitted('alterarContratado')).toEqual([['horario']]);
    expect(sem.get('[data-bloco="passa"]').text()).not.toContain(
      'Mudar conversando'
    );

    const com = await montarContratado(
      contratado({ horario_equipe: horarioParaOServidor(diasDaEquipe()) })
    );
    expect(com.get('[data-horario-da-equipe]').text()).not.toContain('Not set');
    expect(com.get('[data-alterar-horario]').text()).toContain('Change');
  });

  it('has no buttons for whoever only views', async () => {
    const wrapper = await montarContratado(contratado(), {
      podeGerenciar: false,
    });
    expect(wrapper.find('[data-alterar="falar"]').exists()).toBe(false);
    expect(wrapper.find('[data-alterar-horario]').exists()).toBe(false);
    expect(wrapper.get('[data-horario-da-equipe]').text()).toContain('Not set');
  });
});

// #3504 — a página base da Lia: os blocos dos modelos, com a base oficial travada no lugar da base de seguros.
describe('PaginaBlocos · a Lia (cotação)', () => {
  const lia = {
    agent_type: 'insurance_quote',
    cotacao: { nome_corretora: 'Corretora Exemplo', comportamento: 'objetivo' },
  };

  // #3518: o nome da corretora e o jeito de atender ficam no bloco "Corretora e equipe" (CotacaoNaPagina).
  it('shows what she knows and when she hands off, without the name and way line', async () => {
    const wrapper = await montar({ agente: lia, nome: 'Lia', cotacao: true });

    expect(wrapper.find('[data-linha="sabe"]').exists()).toBe(true);
    expect(wrapper.find('[data-linha="jeito"]').exists()).toBe(false);
    expect(wrapper.get('[data-linha="sabe"]').text()).toContain(
      'Besides the official base, Lia uses what your brokerage sends'
    );
    expect(wrapper.get('[data-linha="sabe"]').text()).toContain(
      'Nothing from your brokerage yet'
    );
    const passa = wrapper.get('[data-bloco="passa"]').text();
    expect(passa).toContain(
      'Lia hands the conversation to the team when the person wants to close'
    );
    expect(passa).toContain('This rule is fixed.');
    expect(passa).not.toContain('When it does not know');
    expect(wrapper.find('[data-bloco="testar"]').exists()).toBe(false);
  });

  it('shows the official base locked, with no update, and the way to quoting', async () => {
    const wrapper = await montar({ agente: lia, nome: 'Lia', cotacao: true });
    const linha = wrapper.get('[data-linha="base-oficial"]');

    expect(linha.text()).toContain(
      "Lia already knows the insurers' rules and how to quote each line."
    );
    expect(linha.text()).toContain('send it in What it knows');
    expect(linha.find('button').exists()).toBe(false);
    expect(linha.get('[data-abrir-cotacao]').exists()).toBe(true);
  });

  it('hides the way to quoting from who cannot open it', async () => {
    conta.podeAbrirCotacao = false;
    const wrapper = await montar({ agente: lia, nome: 'Lia', cotacao: true });
    conta.podeAbrirCotacao = true;

    expect(wrapper.find('[data-linha="base-oficial"]').exists()).toBe(true);
    expect(wrapper.find('[data-abrir-cotacao]').exists()).toBe(false);
  });

  it('other agents have no official base line', async () => {
    const wrapper = await montar();
    expect(wrapper.find('[data-linha="base-oficial"]').exists()).toBe(false);
  });
});

// #3622 — o aviso da voz que mudou com o nome aparece no resumo só para quem gerencia (quem pode responder a ele).
describe('aviso da voz (#3622)', () => {
  const voz = {
    genero: 'masculina',
    origem: 'nome',
    aviso: { tipo: 'trocou', voz: 'masculina' },
  };

  it('aparece para quem gerencia', async () => {
    const wrapper = await montar({ agente: { voz } });
    expect(wrapper.find('[data-linha="voz-do-nome"]').exists()).toBe(true);
  });

  it('"Mudar conversando" do erro do aviso abre o Mudar a partir do jeito de falar', async () => {
    const wrapper = await montar({ agente: { voz } });
    wrapper.findComponent({ name: 'AvisoDaVoz' }).vm.$emit('mudar');
    expect(wrapper.emitted('mudar')).toEqual([['jeito']]);
    expect(
      wrapper.findComponent({ name: 'AvisoDaVoz' }).props('podeMudar')
    ).toBe(true);
  });

  it('não aparece para quem só vê, nem sem aviso', async () => {
    expect(
      (await montar({ agente: { voz }, podeGerenciar: false }))
        .find('[data-linha="voz-do-nome"]')
        .exists()
    ).toBe(false);
    expect(
      (await montar({ agente: { voz: { ...voz, aviso: null } } }))
        .find('[data-linha="voz-do-nome"]')
        .exists()
    ).toBe(false);
  });
});
