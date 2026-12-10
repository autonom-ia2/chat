import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import LivreGatilho from '../components/LivreGatilho.vue';

// #3637 — os gatilhos da ligação: cada um explica o que conta, em cinza. O do
// resumo pronto, sem a chave da OpenAI da conta, nunca dispararia: o aviso fica
// âmbar e leva a ativar o resumo (quem pode colocar a chave) ou diz a quem pedir.
vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (chave, valores) =>
      valores ? `${chave} ${Object.values(valores).join(' ')}` : chave,
  }),
}));

const abrir = vi.fn();
vi.mock('vue-router', () => ({
  useRouter: () => ({
    resolve: rota => ({
      href: `/rota/${rota.name}?${new URLSearchParams(rota.query)}`,
    }),
  }),
}));
const passos = vi.fn();
vi.mock('dashboard/api/autonomia/automacoes', () => ({
  default: { passos: (...args) => passos(...args) },
}));

const GATILHOS = [
  'ligacao.recebida',
  'ligacao.perdida',
  'ligacao.encerrada_com_resumo',
].map(tipo => ({
  tipo,
  alvo: 'Conversation',
  frase: tipo,
  grupo: 'ligacao',
  requer: 'ligacoes_no_painel',
}));

const loja = permissoes =>
  createStore({
    getters: {
      getCurrentUser: () => ({
        accounts: [{ id: 1, permissions: permissoes }],
      }),
      getCurrentAccountId: () => 1,
      'agents/getAgents': () => [
        { role: 'administrator', available_name: 'Rodrigo' },
      ],
    },
  });

const montar = (tipo, resumoDasLigacoes, permissoes = ['administrator']) =>
  mount(LivreGatilho, {
    props: {
      modelValue: { tipo },
      gatilhos: GATILHOS,
      resumoDasLigacoes,
    },
    global: { plugins: [loja(permissoes)], mocks: { $t: chave => chave } },
  });

const L = 'AUTOMACAO_LIVRE.GATILHO_DE_LIGACAO';

describe('gatilhos da ligação', () => {
  beforeEach(() => {
    window.open = abrir;
    abrir.mockClear();
  });

  it('a recebida e a perdida explicam o que conta, sem alarme', () => {
    const recebida = montar('ligacao.recebida', 'ativo');
    const perdida = montar('ligacao.perdida', 'sem_chave');

    expect(recebida.find('[data-aviso-ligacao]').text()).toBe(
      `${L}.AVISO_RECEBIDA`
    );
    expect(perdida.find('[data-aviso-ligacao]').text()).toBe(
      `${L}.AVISO_PERDIDA`
    );
    expect(perdida.find('[data-aviso-ligacao]').classes()).not.toContain(
      'bg-n-amber-3'
    );
  });

  it('o resumo com a chave ativa só explica', () => {
    const wrapper = montar('ligacao.encerrada_com_resumo', 'ativo');

    expect(wrapper.find('[data-aviso-ligacao]').text()).toBe(
      `${L}.AVISO_COM_RESUMO`
    );
    expect(wrapper.find('[data-ativar-resumo]').exists()).toBe(false);
  });

  it('o resumo sem a chave avisa e leva quem pode à página da chave, noutra aba; ao voltar, o aviso some', async () => {
    passos.mockResolvedValue({ data: { resumo_das_ligacoes: 'ativo' } });
    const wrapper = montar('ligacao.encerrada_com_resumo', 'sem_chave');
    const aviso = () => wrapper.find('[data-aviso-ligacao]');

    expect(aviso().classes()).toContain('bg-n-amber-3');
    expect(aviso().text()).toContain(`${L}.RESUMO_SEM_CHAVE`);

    await wrapper.find('[data-ativar-resumo]').trigger('click');

    expect(abrir).toHaveBeenCalledWith(
      '/rota/settings_applications_integration?',
      '_blank',
      'noopener'
    );
    expect(aviso().find('p').text()).toBe(`${L}.RESUMO_NOUTRA_ABA`);
    expect(wrapper.find('[data-ativar-resumo]').text()).toBe(
      `${L}.RESUMO_ABRIR_DE_NOVO`
    );

    document.dispatchEvent(new Event('visibilitychange'));
    await flushPromises();

    expect(passos).toHaveBeenCalled();
    expect(aviso().text()).toBe(`${L}.AVISO_COM_RESUMO`);
    expect(aviso().classes()).not.toContain('bg-n-amber-3');
    wrapper.unmount();
  });

  it('quem fechou a outra aba sem colar a chave abre a página de novo pelo mesmo botão', async () => {
    passos.mockResolvedValue({ data: { resumo_das_ligacoes: 'sem_chave' } });
    const ouvir = vi.spyOn(document, 'addEventListener');
    const wrapper = montar('ligacao.encerrada_com_resumo', 'sem_chave');
    const aviso = () => wrapper.find('[data-aviso-ligacao]');

    await wrapper.find('[data-ativar-resumo]').trigger('click');
    document.dispatchEvent(new Event('visibilitychange'));
    await flushPromises();

    expect(aviso().classes()).toContain('bg-n-amber-3');
    expect(aviso().find('p').text()).toBe(`${L}.RESUMO_NOUTRA_ABA`);

    await wrapper.find('[data-ativar-resumo]').trigger('click');

    expect(abrir).toHaveBeenCalledTimes(2);
    expect(
      ouvir.mock.calls.filter(([evento]) => evento === 'visibilitychange')
    ).toHaveLength(1);
    ouvir.mockRestore();
    wrapper.unmount();
  });

  it('quem não pode colocar a chave sabe a quem pedir, sem botão', () => {
    const wrapper = montar('ligacao.encerrada_com_resumo', 'sem_chave', []);

    expect(wrapper.find('[data-aviso-ligacao]').text()).toBe(
      `${L}.RESUMO_SEM_CHAVE_EQUIPE Rodrigo`
    );
    expect(wrapper.find('[data-ativar-resumo]').exists()).toBe(false);
  });

  it('o aviso fala do seletor para o leitor de tela', () => {
    const wrapper = montar('ligacao.perdida', 'ativo');
    const seletor = wrapper.findComponent({ name: 'ChoiceSelect' });
    const id = wrapper.find('[data-aviso-ligacao] p').attributes('id');

    expect(seletor.props('describedBy')).toBe(id);
  });
});
