import { flushPromises, mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import en from 'dashboard/i18n/locale/en/metaAdsComentariosIa.json';
import ptBR from 'dashboard/i18n/locale/pt_BR/metaAdsComentariosIa.json';
import CuidarDono from '../CuidarDono.vue';
import CuidarLigado from '../CuidarLigado.vue';
import PrivadoPrevia from '../PrivadoPrevia.vue';
import { SO_SEGUIDOR } from '../caminhoDoPrivado';
import { painelDoCuidado } from './painelDoCuidado';

// #4039: o que o dono lê antes de guardar um cuidado sem o privado, e o "Mandar para as N pessoas" de quem já tinha pedido o material.
vi.mock('vue-router', () => ({
  useRouter: () => ({
    push: vi.fn(),
    replace: vi.fn(),
    resolve: ({ path }) => ({ fullPath: path }),
  }),
  useRoute: () => ({ path: '/cuidar', params: {}, query: {} }),
}));
vi.mock('dashboard/components-next/contato-relacao/useProximaLigada', () => ({
  useProximaLigada: () => ({ value: false }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params) => ({ name, params }),
    isCloudFeatureEnabled: () => false,
  }),
}));
vi.mock('dashboard/composables/useCanManage', () => ({
  usePermissionGranted: () => ({ value: true }),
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

const global = () => ({
  plugins: [
    createI18n({
      legacy: false,
      locale: 'pt_BR',
      messages: { pt_BR: ptBR, en },
    }),
  ],
  stubs: { 'router-link': { template: '<a><slot /></a>' } },
});

describe('CuidarDono: guardar sem o envio no privado (#4039)', () => {
  const montadas = [];
  afterEach(() => montadas.splice(0).forEach(wrapper => wrapper.unmount()));

  // Abre a mudança e vai ao último passo.
  const noFim = async ({ data, props } = {}) => {
    const wrapper = mount(CuidarDono, {
      props: {
        data: painelDoCuidado({ care: 'on', modes: ['comment'], ...data }),
        preview: vi.fn().mockResolvedValue({ recebe: null, nao: null }),
        promise: vi.fn().mockResolvedValue(true),
        changing: true,
        ...props,
      },
      global: global(),
    });
    montadas.push(wrapper);
    return wrapper;
  };
  const proximo = async wrapper => {
    await wrapper.find('[data-ia-dono-next]').trigger('click');
    await flushPromises();
  };
  const aviso = wrapper => wrapper.find('[data-ia-sem-privado]');
  const passo = wrapper =>
    wrapper.find('[data-ia-dono]').attributes('data-ia-dono-step');

  it('o post promete: avisa, sem travar o guardar', async () => {
    const wrapper = await noFim();
    await proximo(wrapper);

    expect(aviso(wrapper).attributes('data-ia-sem-privado')).toBe('PROMISE');
    expect(aviso(wrapper).text()).toContain(
      'Seu post promete algo a quem comentar'
    );
    const guardar = wrapper.find('[data-ia-dono-start]');
    expect(guardar.text()).toBe('Guardar mudanças');
    await guardar.trigger('click');
    expect(wrapper.emitted('done')[0][0].quem.modes).toEqual(['comment']);
  });

  it('"Ligar" marca o privado, abre o passo da mensagem dizendo o que fez, e pede o rascunho', async () => {
    const draft = vi.fn().mockResolvedValue('Oi! Aqui está o e-book.');
    const wrapper = await noFim({ props: { draft } });
    await proximo(wrapper);
    expect(draft).not.toHaveBeenCalled();

    await wrapper.find('[data-ia-sem-privado-ligar]').trigger('click');
    await flushPromises();

    expect(passo(wrapper)).toBe('2');
    expect(wrapper.find('[data-ia-dono-ligou]').text()).toBe(
      'Para ligar o envio, termine os passos. Agora prepare a mensagem.'
    );
    expect(draft).toHaveBeenCalledTimes(1);
    expect(wrapper.find('[data-ia-dono-message]').element.value).toBe(
      'Oi! Aqui está o e-book.'
    );
    expect(wrapper.text()).toContain('Coloque o material aqui');

    await proximo(wrapper);
    expect(aviso(wrapper).exists()).toBe(false);
    expect(wrapper.find('[data-ia-dono-ligou]').exists()).toBe(false);
    await wrapper.find('[data-ia-dono-start]').trigger('click');
    expect(wrapper.emitted('done')[0][0].quem.modes).toEqual([
      'comment',
      'private',
    ]);
  });

  it('no Instagram, o primeiro passo que falta é como a pessoa recebe', async () => {
    const wrapper = await noFim({ data: { follow_available: true } });
    await proximo(wrapper);
    await wrapper.find('[data-ia-sem-privado-ligar]').trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-ia-dono-ligou]').text()).toContain(
      'Agora escolha como a pessoa recebe.'
    );
  });

  it('o post não promete, ou não deu para perguntar: nenhum aviso', async () => {
    const resposta = [false, null];
    await Promise.all(
      resposta.map(async promete => {
        const promise = vi.fn().mockResolvedValue(promete);
        const wrapper = await noFim({ props: { promise } });
        await proximo(wrapper);
        expect(promise).toHaveBeenCalledTimes(1);
        expect(aviso(wrapper).exists()).toBe(false);
      })
    );
  });

  it('com o privado marcado, nem pergunta', async () => {
    const promise = vi.fn().mockResolvedValue(true);
    const wrapper = await noFim({
      data: { modes: ['comment', 'private'], message: 'Oi!' },
      props: { promise },
    });
    await proximo(wrapper);
    await proximo(wrapper);

    expect(wrapper.find('[data-ia-dono-start]').exists()).toBe(true);
    expect(promise).not.toHaveBeenCalled();
  });

  it('a rede não libera o privado: diz o que acontece, sem botão', async () => {
    const wrapper = await noFim({ data: { private_available: false } });
    await proximo(wrapper);

    expect(aviso(wrapper).attributes('data-ia-sem-privado')).toBe('NOT_HERE');
    expect(wrapper.find('[data-ia-sem-privado-ligar]').exists()).toBe(false);
  });

  it('gente na fila: só esse aviso, o botão diz que desliga, e "Manter" volta o privado sem sair do fim', async () => {
    const wrapper = await noFim({
      data: {
        modes: ['comment', 'private'],
        message: 'Oi!',
        queue: { waiting: 37, retrying: ['1'] },
      },
    });
    await wrapper.findAll('[data-ia-modo]')[1].trigger('click');
    await proximo(wrapper);

    expect(aviso(wrapper).attributes('data-ia-sem-privado')).toBe('QUEUE');
    expect(aviso(wrapper).text()).toContain(
      '38 pessoas estão na fila para receber no privado'
    );
    expect(wrapper.find('[data-ia-dono-start]').text()).toBe(
      'Guardar e desligar o privado'
    );

    await wrapper.find('[data-ia-sem-privado-ligar]').trigger('click');
    await flushPromises();
    expect(aviso(wrapper).exists()).toBe(false);
    expect(wrapper.find('[data-ia-dono-start]').text()).toBe(
      'Guardar mudanças'
    );
  });

  it('na prévia, quem pediu o material fica com o dono, com o motivo certo', async () => {
    const wrapper = await noFim({
      props: {
        preview: vi.fn().mockResolvedValue({
          recebe: null,
          nao: null,
          material: { author: 'lu', network: 'instagram', text: 'TIME' },
        }),
      },
    });
    await proximo(wrapper);

    const exemplo = wrapper.find('[data-ia-dono-example="material"]');
    expect(exemplo.text()).toContain('Fica com você');
    expect(exemplo.text()).toContain('Pediu o que o post promete.');
  });

  it('aberto para pôr o material, começa no passo da mensagem', async () => {
    const wrapper = await noFim({
      data: {
        modes: ['comment', 'private'],
        message: 'Oi!',
        follow_available: true,
      },
      props: { abrirEm: 'mensagem' },
    });

    expect(wrapper.find('[data-ia-dono-message]').exists()).toBe(true);
    expect(wrapper.text()).toContain('Coloque o material aqui');
  });
});

describe('CuidarLigado: "Mandar para as N pessoas" (#4039)', () => {
  const pediu = (id, extra = {}) => ({
    id,
    kind: 'material_pending',
    network: 'instagram',
    author: `pessoa_${id}`,
    text: 'TIME',
    created_time: '2026-12-22T10:00:00Z',
    can_send_private: true,
    can_send_all: true,
    can_turn_on_private: false,
    can_retry: false,
    ...extra,
  });
  const montar = (to_see, { queue, props, ...data } = {}) =>
    mount(CuidarLigado, {
      props: {
        data: painelDoCuidado({
          care: 'on',
          modes: ['comment', 'private'],
          message: 'Oi!',
          to_see,
          queue: { waiting: 0, retrying: [], retried: 0, missed: 0, ...queue },
          ...data,
        }),
        canManage: true,
        ...props,
      },
      global: global(),
    });
  const bloco = wrapper => wrapper.find('[data-ia-material-all]');

  it('um botão para todas, a lista recolhida, e quem o botão não alcança fica à vista', async () => {
    const wrapper = montar([
      pediu('1'),
      pediu('2'),
      pediu('3', { can_send_all: false }),
    ]);

    expect(bloco(wrapper).text()).toContain(
      '2 pessoas ainda não receberam o material'
    );
    const botao = wrapper.find('[data-ia-send-all]');
    expect(botao.text()).toBe('Mandar para as 2 pessoas');
    expect(wrapper.findAll('[data-ia-to-see-row]')).toHaveLength(1);
    expect(wrapper.text()).toContain('pessoa_3');

    await botao.trigger('click');
    expect(wrapper.emitted('send-all')).toHaveLength(1);
    await wrapper.find('[data-ia-material-see]').trigger('click');
    expect(wrapper.findAll('[data-ia-send-private]')).toHaveLength(3);
  });

  it('quem é próximo do dono fica fora do envio para todos, e o cartão diz por quê (#4009)', () => {
    const proxima = pediu('3', { can_send_all: false, close_person: true });
    const motivo = wrapper => wrapper.find('[data-ia-reason]').text();
    const wrapper = montar([pediu('1'), pediu('2'), proxima]);

    expect(motivo(wrapper)).toBe(
      'Também não recebeu. Como é alguém próximo, deixei para você decidir.'
    );
    const botao = wrapper.findAll('[data-ia-send-private]');
    expect(botao).toHaveLength(1);
    expect(botao[0].text()).toBe('Mandar para esta pessoa');
    expect(botao[0].attributes('aria-label')).toContain(
      'Mandar para esta pessoa: '
    );

    // Sem o envio para todos na tela, não há conta para explicar.
    expect(wrapper.find('[data-ia-send-all]').exists()).toBe(true);
    const sozinha = montar([proxima]);
    expect(sozinha.find('[data-ia-send-all]').exists()).toBe(false);
    expect(sozinha.text()).not.toContain('alguém próximo');
    expect(sozinha.text()).not.toContain('Mandar para esta pessoa');
  });

  it('quem saiu da fila porque o privado foi desligado: o motivo certo, e o caminho de ligar', () => {
    const saiu = pediu('1', {
      kind: 'queue_off',
      can_send_private: false,
      can_send_all: false,
      can_turn_on_private: true,
    });
    const wrapper = montar([saiu], { modes: ['comment'] });

    expect(wrapper.find('[data-ia-reason]').text()).toBe(
      'Estava na fila para receber, mas o envio no privado foi desligado.'
    );
    expect(wrapper.find('[data-ia-turn-on-private]').exists()).toBe(true);

    const ligado = montar([
      pediu('1', { kind: 'queue_off' }),
      pediu('2', { kind: 'queue_off' }),
    ]);
    expect(bloco(ligado).text()).toContain(
      '2 pessoas ainda não receberam no privado'
    );
  });

  it('o pedido falhou: o erro no bloco, e o botão vira "Tentar de novo"', async () => {
    const wrapper = montar([pediu('1'), pediu('2')], {
      props: { deNovo: { indo: true, erro: null, qual: 'mandarATodos' } },
    });
    expect(
      wrapper.find('[data-ia-send-all]').attributes('disabled')
    ).toBeDefined();
    const foco = vi.spyOn(HTMLElement.prototype, 'focus');

    await wrapper.setProps({
      deNovo: { indo: false, erro: 'rede', qual: 'mandarATodos' },
    });
    await flushPromises();

    const erro = wrapper.find('[data-ia-send-all-error]');
    expect(erro.text()).toBe(
      'Não consegui começar o envio. Confira a internet e toque em “Tentar de novo”. Ninguém recebe duas vezes.'
    );
    expect(foco.mock.instances).toContain(erro.element);
    expect(wrapper.find('[data-ia-send-all]').text()).toBe('Tentar de novo');
    foco.mockRestore();
  });

  it('mandando pela primeira vez, não diz "de novo"', () => {
    const texto = first_send =>
      montar([], { queue: { retrying: ['1', '2'], first_send } })
        .find('[data-ia-queue-notice="retrying"]')
        .text();

    expect(texto(true)).toContain('Mandando para 2 pessoas');
    expect(texto(false)).toContain('Mandando de novo para 2 pessoas');
  });

  it('ninguém recebeu: um aviso só, com o "Tentar de novo" nele', async () => {
    const recusou = id =>
      pediu(id, {
        kind: 'failed',
        can_send_all: false,
        can_retry: true,
        owner_tried_at: '2026-12-22T11:00:00Z',
      });
    const wrapper = montar([recusou('1'), recusou('2')], {
      queue: { missed: 2, first_send: true },
    });

    expect(wrapper.find('[data-ia-queue-notice="result"]').exists()).toBe(
      false
    );
    const todos = wrapper.find('[data-ia-retry-all]');
    expect(todos.text()).toContain('2 pessoas continuam sem receber');
    expect(todos.text()).toContain('O Instagram não aceitou o envio.');
    await wrapper.find('[data-ia-retry-all-button]').trigger('click');
    expect(wrapper.emitted('retry-all')).toHaveLength(1);
    // O aviso manda abrir a lista e responder no comentário: o botão do cartão faz isso.
    await wrapper.find('[data-ia-retry-all-see]').trigger('click');
    const responder = wrapper.find('[data-ia-reply-comment]');
    expect(responder.text()).toBe('Responder ao comentário');
    await responder.trigger('click');
    expect(wrapper.emitted('reply')[0][0]).toEqual({
      id: '1',
      network: 'instagram',
      responder: true,
    });

    const uma = montar([recusou('1')], {
      queue: { missed: 1, first_send: true },
    });
    expect(uma.find('[data-ia-queue-notice="result"]').text()).toBe(
      'O Instagram não aceitou o envio. 1 pessoa continua sem receber.'
    );
    expect(uma.find('[data-ia-send-private]').exists()).toBe(true);
  });

  it('uma parte recebeu: a boa notícia em cima, e quem faltou só no bloco do "Tentar de novo"', () => {
    const recusou = id =>
      pediu(id, { kind: 'failed', can_send_all: false, can_retry: true });
    const resultado = (to_see, missed) =>
      montar(to_see, { queue: { retried: 10, missed, first_send: true } })
        .find('[data-ia-queue-notice="result"]')
        .text();

    expect(resultado([recusou('1'), recusou('2')], 2)).toBe(
      '10 pessoas receberam.'
    );
    expect(resultado([recusou('1')], 1)).toContain('Faltou 1');
    expect(resultado([recusou('1'), recusou('2')], 3)).toContain('Faltaram 3');
  });

  it('desligou o privado com gente na fila: a tela não promete que elas recebem', async () => {
    const wrapper = montar([], {
      modes: ['comment'],
      queue: { waiting: 37, retrying: ['1'], hours: 2, missed: 3 },
    });

    expect(wrapper.find('[data-ia-queue]').text()).toContain(
      '38 pessoas não vão receber no privado'
    );
    expect(wrapper.find('[data-ia-to-see="waiting"]').exists()).toBe(false);
    await wrapper.find('[data-ia-queue-turn-on]').trigger('click');
    expect(wrapper.emitted('change')).toEqual([['private']]);

    // As primeiras já voltaram para o dono: um botão de ligar só.
    const voltou = pediu('1', {
      kind: 'queue_off',
      can_send_private: false,
      can_send_all: false,
      can_turn_on_private: true,
    });
    const aosPoucos = montar([voltou], {
      modes: ['comment'],
      queue: { waiting: 37 },
    });
    expect(aosPoucos.find('[data-ia-queue-turn-on]').exists()).toBe(false);
    expect(aosPoucos.findAll('[data-ia-turn-on-private]')).toHaveLength(1);
    expect(wrapper.find('[data-ia-queue]').text()).not.toContain('Termino');
    expect(wrapper.find('[data-ia-queue-notice="result"]').exists()).toBe(
      false
    );
  });
});

describe('PrivadoPrevia: para várias pessoas, e sem o material (#4039)', () => {
  const montar = (data = {}, props = {}) =>
    mount(PrivadoPrevia, {
      props: {
        data: painelDoCuidado({ message: 'Oi! Aqui está o e-book.', ...data }),
        item: { id: '1', network: 'instagram', author: 'lu', text: 'TIME' },
        pediuOMaterial: true,
        ...props,
      },
      global: global(),
    });
  const falta = wrapper => wrapper.find('[data-ia-private-no-material]');

  it('diz o número, a mensagem e que não dá para apagar, sem citar uma pessoa', () => {
    const wrapper = montar({}, { pessoas: 12 });

    expect(wrapper.find('[data-ia-private-title]').text()).toBe(
      'Mandar para as 12 pessoas que pediram?'
    );
    expect(wrapper.text()).toContain('Oi! Aqui está o e-book.');
    expect(wrapper.text()).toContain('Depois de mandar, não dá para apagar.');
    expect(wrapper.find('[data-ia-private-commented]').exists()).toBe(false);
  });

  it('sem arquivo, botão nem link no texto, avisa', () => {
    const wrapper = montar({}, { pessoas: 12 });

    expect(falta(wrapper).text()).toContain('Falta o arquivo ou o link.');
  });

  it.each([
    [{ button: { title: 'Abrir', url: 'https://loja.com/e' } }],
    [{ file: { name: 'e-book.pdf' } }],
    [{ message: 'Pegue aqui: https://loja.com/e' }],
  ])('com o material (%o), não avisa', data => {
    expect(falta(montar(data, { pessoas: 2 })).exists()).toBe(false);
  });

  it('"só para quem me segue": confere a mensagem que vem depois do convite', () => {
    const data = {
      delivery: SO_SEGUIDOR,
      path_texts: { opening: 'Oi! Toque aqui.', opening_button: 'Quero' },
    };

    expect(falta(montar(data)).text()).toContain('Depois do convite');
    expect(falta(montar({ ...data, file: { name: 'e.pdf' } })).exists()).toBe(
      false
    );
  });

  it('para quem não esperava o material, não fala dele', () => {
    expect(falta(montar({}, { pediuOMaterial: false })).exists()).toBe(false);
  });
});
