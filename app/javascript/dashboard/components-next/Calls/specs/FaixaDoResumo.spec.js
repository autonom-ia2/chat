// #3508 — a faixa do topo da página Ligações quando o resumo parou pela chave da OpenAI.
import { mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import ptBR from 'dashboard/i18n/locale/pt_BR/ligacaoNoPainel.json';
import FaixaDoResumo from '../FaixaDoResumo.vue';
import { LINK_CREDITO_DA_OPENAI } from 'dashboard/components-next/conversa-canal/ligacao/ligacao';

const push = vi.fn();
vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));

withFullI18n('pt_BR');

const TEXTO = ptBR.LIGACAO_NO_PAINEL;
const ADMIN = { id: 1, accounts: [{ id: 1, permissions: ['administrator'] }] };
const AGENTE = { id: 2, accounts: [{ id: 1, permissions: ['agent'] }] };
const INTEGRACOES = {
  id: 3,
  accounts: [{ id: 1, custom_role_id: 5, permissions: ['integration_manage'] }],
};

const montar = (estado, usuario = ADMIN) =>
  mount(FaixaDoResumo, {
    props: { estado },
    global: {
      plugins: [
        createStore({
          getters: {
            getCurrentUser: () => usuario,
            getCurrentAccountId: () => 1,
            'agents/getAgents': () => [
              { role: 'administrator', name: 'Ana Souza' },
            ],
          },
        }),
      ],
    },
  });

describe('FaixaDoResumo', () => {
  beforeEach(() => push.mockClear());

  it('sem chave, quem administra ativa e volta para a página Ligações', async () => {
    const wrapper = montar('sem_chave');

    expect(wrapper.text()).toContain(TEXTO.GRAVACAO.SEM_CHAVE_TITULO);
    await wrapper.get('[data-ir-para-a-chave]').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'settings_applications_integration',
      params: { integration_id: 'crm_kanban_ai' },
      query: { voltar: 'ligacoes' },
    });
  });

  it('a função com integration_manage também resolve', () => {
    expect(
      montar('chave_invalida', INTEGRACOES)
        .find('[data-ir-para-a-chave]')
        .exists()
    ).toBe(true);
  });

  it('sem crédito, o botão abre a cobrança da OpenAI', async () => {
    const abrir = vi.spyOn(window, 'open').mockImplementation(() => null);
    await montar('sem_credito').get('[data-ir-para-a-chave]').trigger('click');
    expect(abrir).toHaveBeenCalledWith(
      LINK_CREDITO_DA_OPENAI,
      '_blank',
      'noopener'
    );
    abrir.mockRestore();
  });

  it('o atendente lê a quem pedir, sem botão', () => {
    const semChave = montar('sem_chave', AGENTE);
    expect(semChave.find('[data-ir-para-a-chave]').exists()).toBe(false);
    expect(semChave.text()).toContain('Peça para Ana Souza ativar.');

    expect(montar('sem_credito', AGENTE).text()).toContain(
      TEXTO.PAGINA.PARADO_TITULO_ATENDENTE
    );
  });
});
