import { mount } from '@vue/test-utils';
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
  useRoute: () => ({ path: '/app/accounts/1/automacoes/livre/9' }),
  useRouter: () => ({
    resolve: rota => ({
      href: `/rota/${rota.name}?voltar=${rota.query.voltar}`,
    }),
  }),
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

  it('o resumo sem a chave avisa e leva quem pode à página da chave, noutra aba', async () => {
    const wrapper = montar('ligacao.encerrada_com_resumo', 'sem_chave');
    const aviso = wrapper.find('[data-aviso-ligacao]');

    expect(aviso.classes()).toContain('bg-n-amber-3');
    expect(aviso.text()).toContain(`${L}.RESUMO_SEM_CHAVE`);

    await wrapper.find('[data-ativar-resumo]').trigger('click');

    expect(abrir).toHaveBeenCalledWith(
      '/rota/settings_applications_integration?voltar=/app/accounts/1/automacoes/livre/9',
      '_blank',
      'noopener'
    );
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
