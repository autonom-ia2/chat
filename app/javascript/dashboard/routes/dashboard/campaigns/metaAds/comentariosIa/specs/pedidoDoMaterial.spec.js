import { flushPromises, mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import en from 'dashboard/i18n/locale/en/metaAdsComentariosIa.json';
import ptBR from 'dashboard/i18n/locale/pt_BR/metaAdsComentariosIa.json';
import CuidarDono from '../CuidarDono.vue';
import CuidarLigado from '../CuidarLigado.vue';
import { painelDoCuidado } from './painelDoCuidado';

// #4039: quem pediu o material do post a um cuidado que só responde no comentário fica em "Esperando você", com o porquê e o botão
// que leva a ligar o privado.
vi.mock('vue-router', () => ({
  useRouter: () => ({
    push: vi.fn(),
    replace: vi.fn(),
    resolve: ({ path }) => ({ fullPath: path }),
  }),
  useRoute: () => ({ path: '/cuidar', params: {}, query: {} }),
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

const pediu = (id, extra = {}) => ({
  id,
  kind: 'material',
  network: 'instagram',
  author: `pessoa_${id}`,
  text: 'TIME',
  created_time: '2026-12-22T10:00:00Z',
  can_send_private: false,
  can_turn_on_private: true,
  ...extra,
});
const global = locale => ({
  plugins: [
    createI18n({ legacy: false, locale, messages: { pt_BR: ptBR, en } }),
  ],
  stubs: { 'router-link': { template: '<a><slot /></a>' } },
});
const montar = (to_see, { data, props, locale = 'pt_BR' } = {}) =>
  mount(CuidarLigado, {
    props: {
      data: painelDoCuidado({
        care: 'on',
        modes: ['comment'],
        to_see,
        ...data,
      }),
      canManage: true,
      ...props,
    },
    global: global(locale),
  });
const ligar = wrapper => wrapper.findAll('[data-ia-turn-on-private]');
const linhas = wrapper => wrapper.findAll('[data-ia-to-see-row]');

describe('quem pediu o material a um cuidado que só responde no comentário (#4039)', () => {
  it('uma pessoa: o cartão diz o porquê e leva a ligar o privado', async () => {
    const wrapper = montar([pediu('1')]);

    expect(linhas(wrapper)[0].text()).toContain(
      'Pediu o material. Este cuidado não manda no privado.'
    );
    expect(wrapper.find('[data-ia-material-all]').exists()).toBe(false);
    expect(ligar(wrapper)).toHaveLength(1);
    expect(ligar(wrapper)[0].text()).toBe('Ligar o envio no privado');
    expect(wrapper.find('[data-ia-private-none]').exists()).toBe(false);

    await ligar(wrapper)[0].trigger('click');
    expect(wrapper.emitted('change')).toEqual([['private']]);
  });

  it.each([
    ['pt_BR', '3 pessoas pediram o material'],
    ['en', '3 people asked for the material'],
  ])(
    '%s: várias pessoas, um botão só, e a lista recolhida',
    async (locale, titulo) => {
      const wrapper = montar(
        [
          pediu('1'),
          pediu('2'),
          pediu('3'),
          pediu('4', { kind: 'complaint', can_turn_on_private: false }),
        ],
        { locale }
      );

      expect(wrapper.find('[data-ia-material-all]').text()).toContain(titulo);
      expect(ligar(wrapper)).toHaveLength(1);
      expect(linhas(wrapper)).toHaveLength(1);

      const ver = wrapper.find('[data-ia-material-see]');
      expect(ver.attributes('aria-expanded')).toBe('false');
      await ver.trigger('click');
      expect(ver.attributes('aria-expanded')).toBe('true');
      expect(linhas(wrapper)).toHaveLength(4);
      expect(wrapper.findAll('[data-ia-reason]')).toHaveLength(1);
    }
  );

  it('onde ligar o privado não resolve, manda responder no comentário', () => {
    const wrapper = montar([pediu('1', { can_turn_on_private: false })], {
      data: { private_available: false },
      props: { canReply: true },
    });

    expect(ligar(wrapper)).toHaveLength(0);
    expect(wrapper.find('[data-ia-private-none]').exists()).toBe(false);
    expect(wrapper.find('[data-ia-material-none]').text()).toContain(
      'Esta rede ainda não deixa mandar.'
    );
    const responder = wrapper.find('[data-ia-reply-comment]');
    expect(responder.text()).toBe('Responder ao comentário');
    responder.trigger('click');
    expect(wrapper.emitted('reply')[0]).toEqual([
      { id: '1', network: 'instagram', responder: true },
    ]);
  });

  it('com o privado liberado na rede, não culpa a rede', () => {
    const wrapper = montar([pediu('1', { can_turn_on_private: false })]);

    expect(wrapper.find('[data-ia-material-none]').text()).toBe(
      'Aqui não dá para chamar no privado: responda no comentário.'
    );
  });

  it('abrir a lista mostra quem pediu sem esconder a reclamação, e o botão conta só quem falta', async () => {
    const reclamou = pediu('r', {
      kind: 'complaint',
      can_turn_on_private: false,
    });
    const wrapper = montar([
      ...[...Array(12)].map((_, i) => pediu(`${i}`)),
      reclamou,
    ]);
    const motivos = () =>
      linhas(wrapper).map(linha => linha.attributes('data-ia-to-see-row'));

    expect(motivos()).toEqual(['complaint']);
    await wrapper.find('[data-ia-material-see]').trigger('click');
    expect(motivos()).toEqual(['complaint', ...Array(5).fill('material')]);
    expect(wrapper.find('[data-ia-more]').text()).toContain('7 pessoas');
    await wrapper.find('[data-ia-more]').trigger('click');
    expect(linhas(wrapper)).toHaveLength(13);
  });

  it('o botão de que o bloco fala aparece com muitos outros na frente, e o cartão fica no lugar depois do toque', async () => {
    const outros = [...Array(6)].map((_, i) =>
      pediu(`r${i}`, { kind: 'complaint', can_turn_on_private: false })
    );
    const chamar = {
      kind: 'material_pending',
      can_send_private: true,
      can_turn_on_private: false,
    };
    const wrapper = montar(
      [...outros, pediu('1', chamar), pediu('2', chamar)],
      {
        data: { modes: ['comment', 'private'] },
      }
    );

    expect(wrapper.findAll('[data-ia-send-private]')).toHaveLength(2);
    expect(wrapper.find('[data-ia-more]').text()).toContain('1 pessoa');

    await wrapper.setProps({ privados: { 1: { fase: 'na_fila' } } });
    expect(linhas(wrapper).at(-2).text()).toContain('Mandando para');
  });

  it.each([
    [1, 'material', 'Falta ligar o envio no privado. Peça a quem cuida'],
    [3, 'material', 'Falta ligar o envio no privado. Peça a quem cuida'],
    [3, 'material_paused', 'O cuidado está pausado. Para mandar o material'],
  ])(
    'quem não pode mudar o cuidado lê a quem pedir, sem botão (%s, %s)',
    (quantas, kind, texto) => {
      const wrapper = montar(
        [...Array(quantas)].map((_, i) =>
          pediu(`${i}`, { kind, can_turn_on_private: kind === 'material' })
        ),
        { props: { canManage: false } }
      );
      const bloco = wrapper.find('[data-ia-material-all]');

      expect(bloco.text()).toContain(texto);
      expect(bloco.find('button').exists()).toBe(false);
      expect(ligar(wrapper)).toHaveLength(0);
      expect(linhas(wrapper)).toHaveLength(quantas > 1 ? 0 : 1);
    }
  );

  // #4049: todos os motivos, nos dois jeitos de responder e nos dois idiomas.
  it.each([
    ['pt_BR', ptBR, ['responda', 'toque em', 'esperando você', 'sua caixa']],
    ['en', en, ['reply in the', 'reply on', 'tap “', 'waiting for you']],
  ])(
    'quem só vê não lê nenhuma ordem para responder (%s)',
    (locale, textos, ordens) => {
      const motivos = Object.keys(textos.META_ADS_COMMENTS_AI.ON.KIND).filter(
        kind => !['hidden', 'skipped_comment', 'older_comment'].includes(kind)
      );
      [['comment'], ['private']].forEach(modes =>
        motivos.forEach(kind => {
          const lista = ['1', '2'].map(id =>
            pediu(id, { kind, can_turn_on_private: false })
          );
          const wrapper = montar(lista, {
            locale,
            data: { modes, para_quem: 'quem pedir', hidden: lista },
            props: { canManage: false },
          });
          const lido = wrapper
            .findAll('[data-ia-to-see]')
            .map(grupo => grupo.text().toLowerCase())
            .join(' ');
          expect(ordens.filter(ordem => lido.includes(ordem))).toEqual([]);
          expect(wrapper.find('[data-ia-to-see-row]').exists()).toBe(true);
          wrapper.unmount();
        })
      );
    }
  );

  // #4049: o servidor recusa a resposta de quem só vê: nenhum cartão manda responder nem oferece a caixa de resposta.
  it.each([
    ['material', 'Este cuidado não manda no privado: espera uma pessoa da'],
    ['material_pending', 'ainda não recebeu. Espera uma pessoa da equipe.'],
    ['material_older', 'acabou. Espera uma pessoa da equipe.'],
    ['queue_off', 'foi desligado. Espera uma pessoa da equipe.'],
  ])('quem só vê lê que o pedido espera a equipe (%s)', (kind, texto) => {
    const wrapper = montar([pediu('1', { kind, can_turn_on_private: false })], {
      props: { canManage: false },
    });

    expect(wrapper.find('[data-ia-reason]').text()).toContain(texto);
    expect(wrapper.find('[data-ia-material-none]').exists()).toBe(false);
    expect(wrapper.find('[data-ia-reply-comment]').text()).toBe('Ver no post');
    expect(wrapper.text().toLowerCase()).not.toContain('responda');
    expect(wrapper.text()).not.toContain('Esperando você');
  });

  it.each([1, 3])(
    'com o privado ligado e o cuidado pausado, o botão é "Voltar a cuidar" (%s)',
    async quantas => {
      const wrapper = montar(
        [...Array(quantas)].map((_, i) =>
          pediu(`${i}`, { kind: 'material_paused', can_turn_on_private: false })
        ),
        { data: { care: 'paused', modes: ['comment', 'private'] } }
      );
      const voltar = wrapper.findAll('[data-ia-material-resume]');

      expect(voltar).toHaveLength(1);
      expect(wrapper.find('[data-ia-material-all]').exists()).toBe(quantas > 1);
      expect(wrapper.find('[data-ia-private-none]').exists()).toBe(false);
      expect(wrapper.find('[data-ia-material-none]').exists()).toBe(false);
      await voltar[0].trigger('click');
      expect(wrapper.emitted('resume')).toHaveLength(1);
    }
  );

  it('ligado o privado, diz que ninguém recebeu ainda, e cada cartão oferece "Chamar no privado"', () => {
    const chamar = id =>
      pediu(id, {
        kind: 'material_pending',
        can_send_private: true,
        can_turn_on_private: false,
      });
    const data = { modes: ['comment', 'private'] };
    const wrapper = montar([chamar('1'), chamar('2')], { data });
    const bloco = wrapper.find('[data-ia-material-all]');

    expect(bloco.text()).toContain('2 pessoas ainda não receberam o material');
    expect(bloco.text()).toContain('Toque em “Chamar no privado” para mandar.');
    expect(linhas(wrapper)).toHaveLength(2);
    expect(wrapper.findAll('[data-ia-send-private]')).toHaveLength(2);
    expect(ligar(wrapper)).toHaveLength(0);

    // Quem já foi chamado está recebendo: sai da conta.
    const mandando = montar([chamar('1'), chamar('2')], {
      data,
      props: { privados: { 1: { fase: 'na_fila' } } },
    });
    expect(mandando.find('[data-ia-material-all]').text()).toContain(
      '1 pessoa ainda não recebeu o material'
    );
  });

  it('passados os 7 dias, diz que o privado não sai mais', () => {
    const wrapper = montar([
      pediu('1', { kind: 'material_older', can_turn_on_private: false }),
    ]);

    expect(linhas(wrapper)[0].text()).toContain('o prazo de 7 dias');
    expect(ligar(wrapper)).toHaveLength(0);
  });

  it.each([
    ['private', true, ['true', 'true']],
    [null, true, ['true', 'false']],
    ['private', false, ['true', 'false']],
  ])(
    'os passos abertos com %s, privado liberado %s: comentário e privado marcados %s',
    (abrirEm, liberado, marcados) => {
      const wrapper = mount(CuidarDono, {
        props: {
          data: painelDoCuidado({
            care: 'on',
            modes: ['comment'],
            private_available: liberado,
          }),
          preview: vi.fn().mockResolvedValue(null),
          changing: true,
          abrirEm,
        },
        global: global('pt_BR'),
      });

      expect(
        wrapper.find('[data-ia-dono]').attributes('data-ia-dono-step')
      ).toBe('1');
      expect(
        wrapper
          .findAll('[data-ia-modo]')
          .map(opcao => opcao.attributes('aria-checked'))
      ).toEqual(marcados);
      expect(wrapper.find('[data-ia-dono-privado-marcado]').exists()).toBe(
        abrirEm === 'private' && liberado
      );
      wrapper.unmount();
    }
  );

  it.each([
    ['private', '', 1, 'Oi! Aqui está o e-book.'],
    ['private', 'A minha mensagem', 0, 'A minha mensagem'],
    [null, '', 0, ''],
  ])(
    'aberto com %s e a mensagem "%s", pede o começo escrito pela IA %s vez(es)',
    async (abrirEm, message, vezes, esperada) => {
      const draft = vi.fn().mockResolvedValue('Oi! Aqui está o e-book.');
      const wrapper = mount(CuidarDono, {
        props: {
          data: painelDoCuidado({
            care: 'on',
            modes: abrirEm ? ['comment'] : ['comment', 'private'],
            message,
          }),
          preview: vi.fn().mockResolvedValue(null),
          draft,
          changing: true,
          abrirEm,
        },
        global: global('pt_BR'),
      });
      await flushPromises();
      await wrapper.find('[data-ia-dono-next]').trigger('click');

      expect(draft).toHaveBeenCalledTimes(vezes);
      expect(wrapper.find('[data-ia-dono-message]').element.value).toBe(
        esperada
      );
      wrapper.unmount();
    }
  );
});
