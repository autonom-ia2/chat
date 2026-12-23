import { flushPromises, mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import en from 'dashboard/i18n/locale/en/metaAdsComentariosIa.json';
import ptBR from 'dashboard/i18n/locale/pt_BR/metaAdsComentariosIa.json';
import CuidarDono from '../CuidarDono.vue';
import { painelDoCuidado } from './painelDoCuidado';

// #4039: o que o dono lê antes de guardar um cuidado sem o privado.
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
