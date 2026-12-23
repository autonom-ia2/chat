import { mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import en from 'dashboard/i18n/locale/en/metaAdsComentariosIa.json';
import ptBR from 'dashboard/i18n/locale/pt_BR/metaAdsComentariosIa.json';
import CuidarLigado from '../CuidarLigado.vue';
import { SO_SEGUIDOR } from '../caminhoDoPrivado';
import { ANA, painelDoCuidado, rede } from './painelDoCuidado';

// #4059: o cuidado ligado: no alto, quem espera e um botão; embaixo, os outros; por fim, os números.
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
const chaves = vi.hoisted(() => ({ faltam: [] }));
vi.mock('dashboard/composables/useCanManage', () => ({
  usePermissionGranted: chave => ({ value: !chaves.faltam.includes(chave) }),
}));

const NOMES = {
  pt_BR: [
    { Quem: 'Ana', quem: 'Ana', deQuem: 'de Ana' },
    { Quem: 'O agente', quem: 'o agente', deQuem: 'do agente' },
  ],
  en: [
    { Quem: 'Ana', quem: 'Ana', deQuem: 'Ana’s' },
    { Quem: 'The agent', quem: 'the agent', deQuem: 'the agent’s' },
  ],
};
const item = (id, kind, extra = {}) => ({
  id,
  kind,
  network: 'instagram',
  author: `p_${id}`,
  text: `Comentário ${id}`,
  created_time: new Date(Date.now() - 7200000).toISOString(),
  ...extra,
});
const montar = (
  data = {},
  { locale = 'pt_BR', semNome = false, ...props } = {}
) =>
  mount(CuidarLigado, {
    props: {
      data: painelDoCuidado({
        care: 'on',
        modes: ['comment', 'private'],
        message: 'Oi! https://loja.com/e',
        ...data,
      }),
      agente: NOMES[locale][semNome ? 1 : 0],
      nomesDe: ({ author }) => ({ Nome: `@${author}`, nome: `@${author}` }),
      canManage: true,
      ...props,
    },
    global: {
      plugins: [
        createI18n({ legacy: false, locale, messages: { pt_BR: ptBR, en } }),
      ],
    },
  });
const topo = wrapper => wrapper.find('[data-heroi]').text();
const botao = wrapper => wrapper.find('[data-ia-botao]');
const linhas = wrapper => wrapper.findAll('[data-ia-linha]');
const fila = (extra = {}) => ({
  queue: {
    waiting: 0,
    retrying: [],
    hours: 0,
    retried: 0,
    missed: 0,
    ...extra,
  },
});

describe('CuidarLigado (#4059)', () => {
  beforeEach(() => {
    chaves.faltam = [];
  });

  it('uma pessoa: o que houve, o comentário e um botão, uma vez cada', async () => {
    const wrapper = montar({ to_see: [item('1', 'complaint')] });

    expect(topo(wrapper)).toContain('Uma reclamação sem resposta');
    expect(topo(wrapper)).toContain('“Comentário 1”');
    expect(botao(wrapper).text()).toBe('Responder');
    expect(wrapper.find('[data-ia-outras]').exists()).toBe(false);
    await botao(wrapper).trigger('click');
    expect(wrapper.emitted('fazer')[0][0]).toMatchObject({
      id: '1',
      acao: 'responder',
    });
  });

  it('as outras em lista: até duas à vista; com mais, uma e "Ver mais"', async () => {
    const com = quantas =>
      montar({
        to_see: Array.from({ length: quantas }, (_, i) => item(`${i}`, 'kept')),
      });
    expect(linhas(com(3))).toHaveLength(2);
    expect(com(3).find('[data-ia-ver-mais]').exists()).toBe(false);

    const wrapper = com(6);
    expect(linhas(wrapper)).toHaveLength(1);
    expect(linhas(wrapper)[0].text()).toContain('@p_1 perguntou');
    const mais = wrapper.find('[data-ia-ver-mais]');
    expect(mais.text()).toBe('Ver mais 4 pessoas');
    await mais.trigger('click');
    expect(linhas(wrapper)).toHaveLength(5);
    await linhas(wrapper)[4].trigger('click');
    expect(wrapper.emitted('fazer')[0][0].id).toBe('5');
  });

  it.each([
    [
      'failed',
      {},
      'O Instagram não deixou mandar o material',
      'Peça para @p_1 te chamar no Direct.',
    ],
    [
      'failed',
      { network: 'facebook' },
      'O Facebook não deixou mandar o material',
      'Peça para @p_1 te chamar no Messenger.',
    ],
    [
      'expired',
      {},
      'Uma pessoa ainda não recebeu o material',
      'Peça para @p_1 te chamar no Direct.',
    ],
    [
      'unsure',
      { conversation_path: '/c/1' },
      'Veja se a mensagem chegou',
      'Se não chegou, mande por lá.',
    ],
  ])('%s %o: "%s", com a dica do que fazer', (kind, extra, titulo, dica) => {
    const wrapper = montar({ to_see: [item('1', kind, extra)] });
    expect(topo(wrapper)).toContain(titulo);
    expect(wrapper.find('[data-ia-dica]').text()).toBe(dica);
  });

  it('sem material no cuidado, fala da mensagem', () => {
    const wrapper = montar({
      message: 'Oi!',
      to_see: [item('1', 'failed')],
    });
    expect(topo(wrapper)).toContain('O Instagram não deixou mandar a mensagem');
  });

  it('quem só vê: quem espera e o link para mandar a quem resolve, sem nenhum botão de escrita', () => {
    const wrapper = montar(
      { to_see: [item('1', 'kept'), item('2', 'kept')] },
      { canManage: false }
    );
    expect(wrapper.find('[data-ia-dica]').text()).toBe(
      'Só quem cuida da conta responde daqui. Mande o link desta tela para essa pessoa.'
    );
    expect(wrapper.find('[data-ia-copiar-link]').text()).toBe('Copiar o link');
    expect(botao(wrapper).exists()).toBe(false);
    expect(linhas(wrapper)[0].element.tagName).toBe('DIV');
    expect(wrapper.find('[data-ia-ajustes]').exists()).toBe(false);
  });

  it.each([
    ['mandar para todos', 'material_pending', { can_send_all: true }],
    ['mandar de novo', 'failed', { can_send_private: true, can_retry: true }],
    ['ligar o envio', 'material', { can_turn_on_private: true }],
    ['ligar de novo o envio', 'queue_off', { can_turn_on_private: true }],
  ])(
    'quem só vê, no grupo de %s: a quem mandar o link, sem o botão do grupo',
    (_, kind, extra) => {
      const wrapper = montar(
        { to_see: [item('1', kind, extra), item('2', kind, extra)] },
        { canManage: false }
      );
      expect(topo(wrapper)).toContain('2 pessoas');
      expect(topo(wrapper)).toContain(
        'Só quem cuida da conta manda daqui. Mande o link desta tela para essa pessoa.'
      );
      expect(wrapper.find('[data-ia-copiar-link]').exists()).toBe(true);
      expect(botao(wrapper).exists()).toBe(false);
    }
  );

  // #4049: o servidor recusa a escrita de quem só vê. Todos os motivos, sozinhos e em dupla, nos dois jeitos de responder.
  it.each([
    ['pt_BR', ['responda', 'toque em', 'peça para', 'pergunte se', 'ligue o']],
    ['en', ['reply to', 'reply on', 'tap ', 'ask ', 'turn on']],
  ])('quem só vê não lê nenhuma ordem de escrita (%s)', (locale, ordens) => {
    const MOTIVOS = [
      'complaint',
      'material_pending',
      'material_paused',
      'material_older',
      'material',
      'queue_off',
      'failed',
      'expired',
      'unsure',
      'no_private',
      'kept',
      'no_permission',
      'close_person',
      'not_caught',
      'unread',
      'paused',
      'waiting',
      'um_motivo_novo',
    ];
    const PODE = {
      can_send_private: true,
      can_send_all: true,
      can_retry: true,
      can_turn_on_private: true,
    };
    [['comment'], ['private']].forEach(modes =>
      MOTIVOS.forEach(kind =>
        [{}, PODE].forEach(extra =>
          [['1'], ['1', '2']].forEach(ids => {
            const wrapper = montar(
              { modes, to_see: ids.map(id => item(id, kind, extra)) },
              { locale, canManage: false }
            );
            const lido = wrapper.text().toLowerCase();
            expect([
              kind,
              ordens.filter(ordem => lido.includes(ordem)),
            ]).toEqual([kind, []]);
            expect(wrapper.find('[data-ia-primeira]').exists()).toBe(true);
            expect(botao(wrapper).exists()).toBe(false);
            wrapper.unmount();
          })
        )
      )
    );
  });

  it('ninguém esperando: diz isso, com o nome de quem cuida só se estiver de pé', () => {
    const results = { sent: 3, replied: 1, public: 9 };
    expect(topo(montar({ results }))).toContain(
      'Ana está cuidando dos comentários'
    );
    expect(topo(montar({ results }))).toContain(
      'Ninguém precisa de você agora.'
    );
    // Só no privado, com o agente parado: a mensagem ainda sai, e a frase não promete o agente.
    const parado = montar({
      results,
      modes: ['private'],
      responders: [rede({ motivo: 'porta_parada' })],
    });
    expect(topo(parado)).toContain('Tudo em dia');
    expect(topo(montar())).toContain(
      'Assim que alguém comentar, Ana responde.'
    );
  });

  it('comentário recente que não deu para ler: não diz que ninguém precisa dela nem que está tudo em dia', () => {
    const results = { sent: 3, replied: 1, public: 9 };
    ['failed', 'limit'].forEach(motivo => {
      const cuidando = topo(montar({ results, unread_recent: motivo }));
      expect(cuidando).toContain('Ana está cuidando dos comentários');
      expect(cuidando).not.toContain('Ninguém precisa de você');
    });
    // Sem ninguém ainda, também não promete que está começando.
    expect(topo(montar({ unread_recent: 'limit' }))).toContain(
      'Ana está cuidando dos comentários'
    );
    const parado = topo(
      montar({
        results,
        modes: ['private'],
        responders: [rede({ motivo: 'porta_parada' })],
        unread_recent: 'failed',
      })
    );
    expect(parado).toContain('Cuidando dos comentários');
    expect(parado).not.toContain('Tudo em dia');
    // Só para quem segue: a frase não fala de quem espera, e continua valendo.
    const seguidor = topo(
      montar({
        results,
        modes: ['private'],
        delivery: 'followers',
        unread_recent: 'failed',
      })
    );
    expect(seguidor).toContain('Quem pediu recebe depois de seguir você.');
  });

  it('comentário antigo: com tudo em dia, um aparece com a linha dele; vários abrem a lista', async () => {
    const results = { sent: 3, replied: 1, public: 9 };
    const um = montar({ results, to_see: [item('1', 'older')] });
    expect(topo(um)).toContain('1 comentário antigo ficou sem resposta.');
    expect(linhas(um)[0].text()).toContain('Comentário 1');

    const varios = montar({
      results,
      to_see: [item('1', 'older'), item('2', 'older')],
    });
    expect(linhas(varios)[0].text()).toContain('Comentários antigos');
    await linhas(varios)[0].trigger('click');
    expect(varios.emitted('outros')).toHaveLength(1);
  });

  it.each([
    [
      'pt_BR',
      { waiting: 38, hours: 2 },
      'Ana está mandando para 38 pessoas',
      'Termina em cerca de 2 horas. Pode sair desta tela.',
    ],
    [
      'pt_BR',
      { waiting: 1, hours: 1 },
      'Ana está mandando para 1 pessoa',
      'Termina em até 1 hora.',
    ],
    [
      'pt_BR',
      { retrying: ['1', '2'] },
      'Ana está mandando para 2 pessoas',
      'Pode sair desta tela.',
    ],
    [
      'en',
      { waiting: 38, hours: 2 },
      'Ana is sending to 38 people',
      'Done in about 2 hours.',
    ],
  ])('%s, fila %o: "%s"', (locale, queue, frase, apoio) => {
    const wrapper = montar(fila(queue), { locale });
    expect(topo(wrapper)).toContain(frase);
    expect(topo(wrapper)).toContain(apoio);
  });

  it('mandando com gente na fila: a pessoa no alto, e o envio numa linha embaixo', () => {
    const wrapper = montar({
      ...fila({ waiting: 5, hours: 3 }),
      to_see: [item('1', 'complaint')],
    });
    expect(topo(wrapper)).toContain('Uma reclamação sem resposta');
    expect(wrapper.find('[data-ia-andamento]').text()).toBe(
      'Ana está mandando para 5 pessoas. Termina em cerca de 3 horas.'
    );
  });

  it('desligou o envio com gente na fila: diz que elas voltam, sem prometer que recebem nem que está tudo em dia', () => {
    const wrapper = montar({
      ...fila({ waiting: 3, retrying: ['1'] }),
      modes: ['comment'],
    });
    expect(topo(wrapper)).toContain(
      'O envio foi desligado. 4 pessoas voltam para você em alguns minutos.'
    );
    expect(topo(wrapper)).not.toContain('Ninguém precisa de você');
    expect(topo(wrapper)).not.toContain('mandando');
  });

  it('pausado: o botão volta a cuidar, e quem espera continua embaixo, um por um', async () => {
    const wrapper = montar({
      care: 'paused',
      ...fila({ waiting: 5 }),
      to_see: [item('1', 'complaint'), item('2', 'waiting')],
    });
    expect(topo(wrapper)).toContain('Você pausou as respostas');
    expect(topo(wrapper)).toContain('Faltam 5 pessoas receberem.');
    expect(linhas(wrapper)).toHaveLength(2);
    expect(wrapper.text()).not.toContain('ainda não leu');
    await botao(wrapper).trigger('click');
    expect(wrapper.emitted('voltarACuidar')).toHaveLength(1);

    const soVe = montar({ care: 'paused' }, { canManage: false });
    expect(topo(soVe)).toContain('As respostas estão pausadas');
    expect(topo(soVe)).toContain('Copiar o link');
  });

  it.each([
    [
      'porta_parada',
      'Ana parou de responder',
      'Abrir a página de Ana',
      'abrirAgente',
    ],
    [
      'sem_porta',
      'Falta escolher quem responde',
      'Escolher o agente',
      'escolher',
    ],
    [
      'sem_chave',
      'Falta conectar a IA da conta.',
      'Ver o que falta',
      'escolher',
    ],
    ['sem_caixa', 'Falta conectar o Instagram.', 'Ver o que falta', 'escolher'],
  ])('sem quem responda (%s): "%s"', async (motivo, frase, rotulo, evento) => {
    const semAgente = motivo === 'sem_porta' ? { agente: null } : {};
    const wrapper = montar({ responders: [rede({ motivo, ...semAgente })] });
    expect(topo(wrapper)).toContain(frase);
    expect(botao(wrapper).text()).toBe(rotulo);
    await botao(wrapper).trigger('click');
    expect(wrapper.emitted(evento)).toHaveLength(1);
    if (evento === 'abrirAgente')
      expect(wrapper.emitted(evento)[0]).toEqual([ANA.id]);
  });

  it('o agente parou, e quem vê não abre Agentes: manda o link', () => {
    chaves.faltam = ['autonomia_view', 'autonomia_manage'];
    const wrapper = montar({ responders: [rede({ motivo: 'porta_parada' })] });
    expect(topo(wrapper)).toContain(
      'Mande o link desta tela para quem cuida da conta ligar Ana de novo.'
    );
    expect(botao(wrapper).text()).toBe('Copiar o link');
  });

  it('os números: um cartão, no singular e no plural; sem nada ainda, não aparece', () => {
    const numeros = (results, extra) =>
      montar({ results, ...extra })
        .find('[data-ia-numeros]')
        .findAll('span')
        .map(span => span.text());
    expect(montar().find('[data-ia-numeros]').exists()).toBe(false);
    expect(numeros({ sent: 41, replied: 1, public: 0 })).toEqual([
      '41',
      'receberam',
      '1',
      'respondeu',
    ]);
    expect(
      numeros(
        {
          sent: 41,
          path: { asked: 41, tapped: 33, received: 29, new_followers: 18 },
        },
        { delivery: SO_SEGUIDOR }
      )
    ).toEqual(['41', 'pediram', '29', 'receberam', '18', 'novos seguidores']);
  });

  it('a conexão caiu: o alto é do aviso, e a fila não aparece', () => {
    const wrapper = montar(
      { to_see: [item('1', 'kept')], results: { sent: 2 } },
      { semTopo: true }
    );
    expect(wrapper.find('[data-heroi]').exists()).toBe(false);
    expect(wrapper.find('[data-ia-primeira]').exists()).toBe(false);
    expect(wrapper.find('[data-ia-numeros]').exists()).toBe(true);
  });

  // Nenhuma frase pode ficar com um buraco no lugar do nome, nem com a chave crua.
  it.each(['pt_BR', 'en'])('sem um nome só, diz "o agente" (%s)', locale => {
    const casos = [
      {},
      { care: 'paused' },
      { responders: [rede({ motivo: 'porta_parada' })] },
      { to_see: [item('1', 'waiting')] },
      { to_see: [item('1', 'material', { can_turn_on_private: true })] },
      fila({ waiting: 5, hours: 2 }),
    ];
    casos.forEach(data => {
      const lido = montar(data, { locale, semNome: true }).text();
      expect(lido).not.toContain('Ana');
      expect(lido).not.toContain('{');
      expect(lido).not.toContain('META_ADS');
    });
  });
});
