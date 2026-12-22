import { flushPromises, mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import ptBR from 'dashboard/i18n/locale/pt_BR/metaAdsComentariosIa.json';
import CuidarDono from '../CuidarDono.vue';
import { ENTREGA_DIRETA, painelDoCuidado } from './painelDoCuidado';

// #2458: o que a IA escreveria para cada comentário, no último passo, e o que já vem decidido ali (AjustesDoFim): quem ela
// chama no privado e o jeito de escrever. Mudar refaz a prévia; "Ligar" leva tudo em `escrita`.
const rota = { path: '/cuidar', params: {}, query: {} };
vi.mock('vue-router', () => ({
  useRouter: () => ({
    push: vi.fn(),
    replace: vi.fn(),
    resolve: ({ path, query }) => ({
      fullPath: `${path}?${new URLSearchParams(query)}`,
    }),
  }),
  useRoute: () => rota,
}));
vi.mock('dashboard/components-next/contato-relacao/useProximaLigada', () => ({
  useProximaLigada: () => ({ value: false }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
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

const painel = (extra = {}) =>
  painelDoCuidado({
    modes: ['private'],
    message: 'Oi! O seguro sai a partir de R$ 39.',
    ...extra,
  });
const QUEM = { modes: ['private'], agent_id: null };
const PADRAO = 'Quem quiser o que foi oferecido';

const montadas = [];
const montar = ({ data = painel(), preview } = {}) => {
  const wrapper = mount(CuidarDono, {
    props: { data, preview: preview || vi.fn().mockResolvedValue(null) },
    global: {
      plugins: [
        createI18n({
          legacy: false,
          locale: 'pt_BR',
          messages: { pt_BR: ptBR },
        }),
      ],
    },
  });
  montadas.push(wrapper);
  return wrapper;
};
const proximo = wrapper => wrapper.find('[data-ia-dono-next]');
const chips = wrapper => wrapper.findAll('[data-ia-dono-suggestion]');
const irAoFim = async wrapper => {
  await proximo(wrapper).trigger('click');
  await proximo(wrapper).trigger('click');
  await flushPromises();
};
const mudar = async (wrapper, linha) => {
  if (!wrapper.find('[data-ia-ajuste-mudar]').exists())
    await wrapper.find('[data-ia-ajustes-abrir]').trigger('click');
  await wrapper.find(`[data-ia-ajuste-mudar="${linha}"]`).trigger('click');
};
const pronto = async wrapper => {
  await wrapper.find('[data-ia-ajuste-pronto]').trigger('click');
  await flushPromises();
};

describe('CuidarDono com a IA escrevendo (#2458)', () => {
  afterEach(() => {
    montadas.splice(0).forEach(wrapper => wrapper.unmount());
  });

  it('quem eu chamo: o cuidado novo começa com a oferta, e os chips somam numa frase só', async () => {
    const preview = vi.fn().mockResolvedValue(null);
    const wrapper = montar({ preview });
    await irAoFim(wrapper);
    await mudar(wrapper, 'WHO');

    expect(chips(wrapper)[0].attributes('aria-pressed')).toBe('true');
    expect(wrapper.find('[data-ia-dono-who]').element.value).toBe(PADRAO);

    await chips(wrapper)[1].trigger('click');
    await pronto(wrapper);

    expect(preview).toHaveBeenLastCalledWith(
      'Quem quiser o que foi oferecido ou perguntar o preço',
      { assuntoProibido: '', tom: '' },
      { ...QUEM, ...ENTREGA_DIRETA },
      'Oi! O seguro sai a partir de R$ 39.'
    );
  });

  it('quem eu chamo: ao reabrir, os chips gravados (pela chave) voltam marcados', async () => {
    const wrapper = montar({
      data: painel({ para_quem: 'Quem pedir o link', temas: ['link'] }),
    });
    await irAoFim(wrapper);
    await mudar(wrapper, 'WHO');

    expect(chips(wrapper).map(chip => chip.attributes('aria-pressed'))).toEqual(
      ['false', 'false', 'true', 'false']
    );
  });

  it('quem eu chamo: a frase reescrita pelo dono não é trocada pelos chips; vazia ou longa demais não fecha', async () => {
    const wrapper = montar();
    await irAoFim(wrapper);
    await mudar(wrapper, 'WHO');
    const campo = wrapper.find('[data-ia-dono-who]');
    await campo.setValue('Quem quer viajar');
    await chips(wrapper)[2].trigger('click');
    expect(campo.element.value).toBe('Quem quer viajar');

    const botao = wrapper.find('[data-ia-ajuste-pronto]');
    await campo.setValue('  ');
    expect(botao.element.disabled).toBe(true);
    await campo.setValue('a'.repeat(501));
    expect(wrapper.find('[data-ia-dono-who-too-long]').exists()).toBe(true);
    expect(botao.element.disabled).toBe(true);
  });

  it('como fica: pede a prévia com o assunto e o tom, e mostra o que a IA escreveria', async () => {
    const preview = vi.fn().mockResolvedValue({
      recebe: {
        id: '1',
        author: 'carla',
        text: 'Quanto custa pra Europa?',
        network: 'instagram',
        written: {
          dm: 'Para a Europa, a partir de R$ 39 por dia.',
          comment: 'Te mandei no direct!',
        },
      },
      nao: null,
      dono: {
        id: '2',
        author: 'joao',
        text: 'E o meu reembolso?',
        network: 'instagram',
      },
    });
    const wrapper = montar({
      data: painel({ assunto_proibido: 'reembolso' }),
      preview,
    });
    await irAoFim(wrapper);

    expect(preview).toHaveBeenCalledWith(
      PADRAO,
      { assuntoProibido: 'reembolso', tom: '' },
      { ...QUEM, ...ENTREGA_DIRETA },
      'Oi! O seguro sai a partir de R$ 39.'
    );
    expect(wrapper.find('[data-ia-dono-bubble]').text()).toBe(
      'Para a Europa, a partir de R$ 39 por dia.'
    );
    expect(wrapper.find('[data-ia-dono-written-comment]').text()).toBe(
      'Te mandei no direct!'
    );
    expect(wrapper.find('[data-ia-dono-phrase]').exists()).toBe(false);
    expect(wrapper.find('[data-ia-dono-example="dono"]').text()).toContain(
      'reembolso'
    );
  });

  it('como fica: o agente não saberia: diz que fica com o dono, sem balão', async () => {
    const preview = vi.fn().mockResolvedValue({
      recebe: {
        id: '1',
        author: 'carla',
        text: 'Cobre paraquedas?',
        network: 'instagram',
        kept_for_owner: true,
      },
      nao: null,
    });
    const wrapper = montar({ preview });
    await irAoFim(wrapper);

    expect(wrapper.find('[data-ia-dono-kept]').exists()).toBe(true);
    expect(wrapper.find('[data-ia-dono-bubble]').exists()).toBe(false);
    // O selo diz que fica com o dono, nunca "Chamo no privado".
    const exemplo = wrapper.find('[data-ia-dono-example="recebe"]').text();
    expect(wrapper.find('[data-ia-dono-kept-badge]').text()).toBe(
      'Fica com você'
    );
    expect(exemplo).not.toContain('Chamo no privado');
  });

  it('o jeito de escrever refaz a prévia, e "Ligar" leva tudo', async () => {
    const preview = vi.fn().mockResolvedValue(null);
    const wrapper = montar({ preview });
    await irAoFim(wrapper);
    await mudar(wrapper, 'TONE');
    await wrapper.find('[data-ia-ajuste-campo]').setValue('mais formal');
    await pronto(wrapper);

    expect(preview).toHaveBeenLastCalledWith(
      PADRAO,
      { assuntoProibido: '', tom: 'mais formal' },
      { ...QUEM, ...ENTREGA_DIRETA },
      'Oi! O seguro sai a partir de R$ 39.'
    );
    await wrapper.find('[data-ia-dono-start]').trigger('click');
    expect(wrapper.emitted('done')[0][0]).toEqual({
      message: 'Oi! O seguro sai a partir de R$ 39.',
      paraQuem: PADRAO,
      phrase: 'Te mandei no privado!',
      escrita: {
        temas: ['offer'],
        assuntoProibido: '',
        tom: 'mais formal',
      },
      quem: QUEM,
      entrega: { delivery: 'direct', button: null, file: null },
      ligar: true,
    });
  });

  it('sem a escrita, "Ligar" e a prévia vão sem `escrita`, e não há jeito de escrever para mudar', async () => {
    const preview = vi.fn().mockResolvedValue(null);
    const wrapper = montar({
      data: painel({ writes: undefined, para_quem: 'Quem perguntar o preço' }),
      preview,
    });
    await irAoFim(wrapper);

    expect(preview).toHaveBeenCalledWith(
      'Quem perguntar o preço',
      undefined,
      { ...QUEM, ...ENTREGA_DIRETA },
      'Oi! O seguro sai a partir de R$ 39.'
    );
    await wrapper.find('[data-ia-ajustes-abrir]').trigger('click');
    expect(wrapper.find('[data-ia-ajuste-mudar="TONE"]').exists()).toBe(false);
    await wrapper.find('[data-ia-dono-start]').trigger('click');
    expect(wrapper.emitted('done')[0][0].escrita).toBeUndefined();
  });
});
