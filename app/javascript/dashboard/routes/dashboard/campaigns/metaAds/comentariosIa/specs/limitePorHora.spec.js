import { mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import en from 'dashboard/i18n/locale/en/metaAdsComentariosIa.json';
import ptBR from 'dashboard/i18n/locale/pt_BR/metaAdsComentariosIa.json';
import CuidarLigado from '../CuidarLigado.vue';
import { SO_SEGUIDOR } from '../caminhoDoPrivado';
import { painelDoCuidado } from './painelDoCuidado';

// #4010: o limite de mensagens por hora da Meta, na tela do cuidado ligado.
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params) => ({ name, params }),
    isCloudFeatureEnabled: () => false,
  }),
}));
vi.mock('dashboard/composables/useCanManage', () => ({
  usePermissionGranted: () => ({ value: true }),
}));
vi.mock(
  'dashboard/routes/dashboard/autonomia/agentes/composables/usePermissoesDaJornada',
  () => ({
    usePermissoesDaJornada: () => ({ podeConectarCanal: { value: true } }),
  })
);

const recusado = id => ({
  id,
  kind: 'failed',
  network: 'instagram',
  author: `pessoa_${id}`,
  text: 'Eu quero!',
  created_time: '2026-12-22T10:00:00Z',
  can_send_private: true,
  can_retry: true,
});
const montar = (data = {}, props = {}, locale = 'pt_BR') =>
  mount(CuidarLigado, {
    props: {
      data: painelDoCuidado({ care: 'on', modes: ['private'], ...data }),
      canManage: true,
      ...props,
    },
    global: {
      plugins: [
        createI18n({ legacy: false, locale, messages: { pt_BR: ptBR, en } }),
      ],
      stubs: { 'router-link': { template: '<a><slot /></a>' } },
    },
  });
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
const aviso = (wrapper, qual) =>
  wrapper.find(`[data-ia-queue-notice="${qual}"]`);

describe('CuidarLigado: o limite por hora da Meta (#4010)', () => {
  it('sem fila, nenhum aviso', () => {
    expect(montar(fila()).find('[data-ia-queue]').exists()).toBe(false);
    expect(montar().find('[data-ia-queue]').exists()).toBe(false);
  });

  it.each([
    ['pt_BR', 38, 2, 'Faltam 38 pessoas. Termino em cerca de 2 horas.'],
    ['pt_BR', 1, 1, 'Falta 1 pessoa. Termino em até 1 hora.'],
    ['en', 38, 2, '38 people to go. I will finish in about 2 hours.'],
  ])('%s: %s esperam a vez, %s h', (locale, waiting, hours, texto) => {
    const wrapper = montar(fila({ waiting, hours }), {}, locale);
    expect(aviso(wrapper, 'waiting').text()).toContain(texto);
  });

  it('o Facebook é chamado pelo nome', () => {
    const wrapper = montar({
      ...fila({ waiting: 2, hours: 1 }),
      network: 'facebook',
    });
    expect(aviso(wrapper, 'waiting').text()).toContain(
      'O Facebook limita as mensagens por hora.'
    );
  });

  it('pausado: diz quantas estão na fila e o que acontece ao voltar, sem prometer hora', () => {
    const wrapper = montar({
      ...fila({ waiting: 38, hours: 2, retrying: ['1', '2'] }),
      care: 'paused',
    });
    expect(aviso(wrapper, 'paused').text()).toContain(
      '40 pessoas estão na fila.'
    );
    expect(aviso(wrapper, 'paused').text()).toContain('Volte a cuidar');
    expect(aviso(wrapper, 'waiting').exists()).toBe(false);
  });

  it('sem conseguir ler os comentários: o aviso do alto é o único caminho', () => {
    const wrapper = montar(fila({ waiting: 38, hours: 2 }), {
      semLeitura: true,
    });
    expect(aviso(wrapper, 'waiting').exists()).toBe(false);
  });

  it('várias recusadas: "Esperando você" no alto, um botão para todas e a lista recolhida', async () => {
    const outro = { ...recusado('9'), kind: 'complaint', can_retry: false };
    const wrapper = montar({
      ...fila(),
      to_see: [recusado('1'), recusado('2'), outro],
    });
    const html = wrapper.html();
    expect(html.indexOf('data-ia-to-see="waiting"')).toBeLessThan(
      html.indexOf('data-ia-badge')
    );
    expect(wrapper.find('[data-ia-retry-all]').text()).toContain(
      '2 pessoas ficaram sem receber'
    );
    // A reclamação não é recusa: continua à vista.
    expect(wrapper.text()).toContain('pessoa_9');
    expect(wrapper.text()).not.toContain('pessoa_1');

    const ver = wrapper.find('[data-ia-retry-all-see]');
    expect(ver.attributes('aria-expanded')).toBe('false');
    await ver.trigger('click');
    expect(wrapper.text()).toContain('pessoa_1');
    expect(ver.attributes('aria-expanded')).toBe('true');
    // O botão de todos já resolve estes: o cartão não repete outro.
    expect(
      wrapper
        .find('[data-ia-to-see-row="failed"] [data-ia-send-private]')
        .exists()
    ).toBe(false);

    await wrapper.find('[data-ia-retry-all-button]').trigger('click');
    expect(wrapper.emitted('retry-all')).toHaveLength(1);
  });

  it('uma só recusada fica no cartão dela; quem não pode mudar o cuidado não vê o botão', () => {
    expect(
      montar({ to_see: [recusado('1')] })
        .find('[data-ia-retry-all]')
        .exists()
    ).toBe(false);
    expect(
      montar({ to_see: [recusado('1'), recusado('2')] }, { canManage: false })
        .find('[data-ia-retry-all]')
        .exists()
    ).toBe(false);
  });

  it('lista longa: os cinco primeiros, e um botão para o resto', async () => {
    const wrapper = montar({
      to_see: [...Array(9)].map((_, i) => ({
        ...recusado(`${i}`),
        can_retry: false,
      })),
    });
    const linhas = () => wrapper.findAll('[data-ia-to-see-row]').length;
    expect(linhas()).toBe(5);
    expect(wrapper.find('[data-ia-more]').text()).toBe('Ver mais 4 pessoas');

    await wrapper.find('[data-ia-more]').trigger('click');
    expect(linhas()).toBe(9);
    expect(wrapper.find('[data-ia-more]').exists()).toBe(false);
  });

  it('mandando de novo: diz para quantas, sem o resultado de antes', () => {
    const wrapper = montar(fila({ retrying: ['1', '2'], retried: 5 }));
    expect(aviso(wrapper, 'retrying').text()).toContain(
      'Mandando de novo para 2 pessoas'
    );
    expect(aviso(wrapper, 'result').exists()).toBe(false);
  });

  it('a lista do pedido se perdeu: diz que continua mandando, sem prometer o aviso do fim nem dar um total', () => {
    const wrapper = montar(fila({ retrying: ['2'], total_unknown: true }));
    expect(aviso(wrapper, 'retrying').text()).toContain(
      'Pode sair desta tela. Eu continuo mandando.'
    );
    expect(aviso(wrapper, 'retrying').text()).not.toContain('Aviso aqui');

    const acabou = montar(fila());
    expect(aviso(acabou, 'result').exists()).toBe(false);
  });

  it.each([
    ['direct', 38, 0, 'Pronto. 38 pessoas receberam.'],
    ['direct', 1, 0, 'Pronto. 1 pessoa recebeu.'],
    [SO_SEGUIDOR, 38, 0, 'Pronto. Mandei o botão para 38 pessoas.'],
    [
      SO_SEGUIDOR,
      36,
      2,
      'Mandei o botão para 36 pessoas. Faltaram 2: veja em “Esperando você”.',
    ],
    [
      'direct',
      0,
      38,
      'Tentei de novo e o Instagram não aceitou. 38 pessoas continuam sem receber. Toque em “Chamar no privado” em cada uma ou responda no comentário.',
    ],
  ])(
    'terminou (%s, %s sim, %s não): %s',
    (delivery, retried, missed, texto) => {
      const wrapper = montar({ ...fila({ retried, missed }), delivery });
      expect(aviso(wrapper, 'result').text()).toBe(texto);
    }
  );

  it('várias pessoas passaram dos 7 dias: o motivo aparece uma vez, no alto', () => {
    const wrapper = montar({
      to_see: ['1', '2'].map(id => ({
        ...recusado(id),
        kind: 'expired',
        can_retry: false,
        can_send_private: false,
      })),
    });
    expect(wrapper.find('[data-ia-expired-all]').text()).toContain(
      '2 pessoas passaram dos 7 dias'
    );
    expect(wrapper.find('[data-ia-reason]').exists()).toBe(false);
  });

  it('sem conseguir ler, a lista vazia não diz que nada precisa da pessoa', () => {
    const wrapper = montar(fila(), { semLeitura: true });
    expect(wrapper.text()).toContain('Quando o Instagram voltar');
    expect(wrapper.text()).not.toContain('nada precisa de você');
  });

  it('sem conseguir ler os comentários: não diz que terminou, porque não sabe quem ficou de fora', () => {
    const wrapper = montar({ ...fila({ retried: 36 }), status: 'needs_login' });
    expect(aviso(wrapper, 'result').exists()).toBe(false);
  });

  it('o pedido falhou: o motivo aparece junto do botão, com o foco', async () => {
    const wrapper = mount(
      { ...CuidarLigado },
      {
        attachTo: document.body,
        props: {
          data: painelDoCuidado({
            care: 'on',
            modes: ['private'],
            to_see: [recusado('1'), recusado('2')],
          }),
          canManage: true,
          deNovo: { indo: true, erro: null },
        },
        global: {
          plugins: [
            createI18n({
              legacy: false,
              locale: 'pt_BR',
              messages: { pt_BR: ptBR },
            }),
          ],
          stubs: { 'router-link': { template: '<a><slot /></a>' } },
        },
      }
    );
    await wrapper.setProps({ deNovo: { indo: false, erro: 'rede' } });
    await wrapper.vm.$nextTick();
    const erro = wrapper.find('[data-ia-retry-all-error]');
    expect(erro.text()).toContain('Confira a internet');
    expect(document.activeElement).toBe(erro.element);
    wrapper.unmount();
  });

  it('passaram os 7 dias antes da vez: o cartão diz o porquê e o que fazer', () => {
    const wrapper = montar({
      to_see: [
        {
          ...recusado('1'),
          kind: 'expired',
          can_send_private: false,
          can_retry: false,
        },
      ],
    });
    expect(wrapper.text()).toContain('passaram antes da vez desta pessoa');
  });
});
