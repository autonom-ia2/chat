// #3606 — a ligação da agente de IA sem gravação: o resumo sai das falas. Quando ele não sai ("não deu", sem resumo,
// sem crédito), a linha tem o mesmo caminho da gravação: "Tentar de novo", "Resumir" ou "Tentar agora".
import { flushPromises, mount } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import ptBR from 'dashboard/i18n/locale/pt_BR/ligacaoNoPainel.json';
import LigacoesWahaAPI from 'dashboard/api/ligacoesWaha';
import FalasAoVivo from '../FalasAoVivo.vue';

vi.mock('vue-router', () => ({
  useRouter: () => ({ push: vi.fn(), resolve: () => ({ href: '/' }) }),
}));
vi.mock('dashboard/api/ligacoesWaha', () => ({
  default: { resumir: vi.fn() },
}));

withFullI18n('pt_BR');

const GRAVACAO = ptBR.LIGACAO_NO_PAINEL.GRAVACAO;
const CONVERSA = ptBR.LIGACAO_NO_PAINEL.CONVERSA;
const ADMIN = { id: 1, accounts: [{ id: 1, permissions: ['administrator'] }] };
const FALAS = [
  { lado: 'cliente', texto: 'Quero cotar o seguro.', t: 1 },
  { lado: 'agente', texto: 'Claro, me passa a placa.', t: 3 },
];

const montar = (resumo, extras = {}) =>
  mount(FalasAoVivo, {
    props: {
      callId: 'C1',
      ligacaoId: 9,
      agente: 'Bia',
      encerrada: true,
      doServidor: FALAS,
      resumo,
      conversationId: 42,
      ...extras,
    },
    global: {
      plugins: [
        createStore({
          getters: {
            getCurrentUser: () => ADMIN,
            getCurrentAccountId: () => 1,
            getCurrentCustomRoleId: () => null,
            getSelectedChat: () => ({ meta: { sender: { name: 'Carlos' } } }),
            'agents/getAgents': () => [
              { role: 'administrator', name: 'Ana Souza' },
            ],
          },
        }),
      ],
    },
  });

describe('FalasAoVivo: o resumo das falas que não saiu tem caminho', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    LigacoesWahaAPI.resumir.mockReset();
  });

  it('"não deu": "Tentar de novo" pede o resumo e a linha passa a dizer que ele vem', async () => {
    LigacoesWahaAPI.resumir.mockResolvedValue({});
    const wrapper = montar({ estado: 'nao_deu', em: 100 });

    expect(wrapper.get('[data-resumo-nao-deu]').text()).toContain(
      GRAVACAO.NAO_DEU
    );
    expect(wrapper.text()).toContain('Quero cotar o seguro.');

    await wrapper.get('[data-tentar-de-novo]').trigger('click');
    await flushPromises();

    expect(LigacoesWahaAPI.resumir).toHaveBeenCalledWith(9);
    expect(wrapper.find('[data-resumo-nao-deu]').exists()).toBe(false);
    expect(wrapper.text()).toContain(GRAVACAO.FAZENDO);

    // O servidor desistiu de novo: o caminho volta, dizendo que tentou.
    await wrapper.setProps({ resumo: { estado: 'nao_deu', em: 160 } });
    expect(wrapper.find('[data-tentar-de-novo]').exists()).toBe(true);
    expect(wrapper.text()).toContain(CONVERSA.NAO_DEU_DE_NOVO);
  });

  it('o pedido que não sai diz para tocar de novo, sem a palavra erro', async () => {
    LigacoesWahaAPI.resumir.mockRejectedValue(new Error('rede'));
    const wrapper = montar({ estado: 'nao_deu', em: 100 });

    await wrapper.get('[data-tentar-de-novo]').trigger('click');
    await flushPromises();

    expect(wrapper.text()).toContain(GRAVACAO.TENTAR_FALHOU);
    expect(wrapper.find('[data-tentar-de-novo]').exists()).toBe(true);
    expect(wrapper.text().toLowerCase()).not.toContain('erro');
  });

  it('sem resumo (a conta já resolveu a chave): "Resumir"', async () => {
    LigacoesWahaAPI.resumir.mockResolvedValue({});
    const wrapper = montar({ estado: 'sem_resumo', em: 100 });

    expect(wrapper.text()).toContain(GRAVACAO.SEM_RESUMO);
    expect(wrapper.get('[data-tentar-de-novo]').text()).toBe(GRAVACAO.RESUMIR);
  });

  it('sem crédito: quem administra tem "Tentar agora", o mesmo pedido', async () => {
    LigacoesWahaAPI.resumir.mockResolvedValue({});
    const wrapper = montar({ estado: 'sem_credito', em: 100 });

    await wrapper.get('[data-tentar-agora]').trigger('click');
    await flushPromises();

    expect(LigacoesWahaAPI.resumir).toHaveBeenCalledWith(9);
    expect(wrapper.text()).toContain(GRAVACAO.FAZENDO);

    // O crédito ainda não chegou: o bloco volta, dizendo que tentou.
    await wrapper.setProps({ resumo: { estado: 'sem_credito', em: 160 } });
    expect(wrapper.get('[data-ainda-sem-credito]').text()).toBe(
      CONVERSA.AINDA_SEM_CREDITO
    );
    expect(wrapper.find('[data-tentar-agora]').exists()).toBe(true);
  });

  // #3748 (B2): o resumo da ligação feita pela empresa diz o motivo de ter ligado.
  it('o resumo com a marca de motivo: "Motivo:" no lugar de "Pedido:"', () => {
    const wrapper = montar({
      estado: 'pronto',
      quis: 'Confirmar a visita.',
      motivo: true,
    });
    expect(wrapper.text()).toContain(`${GRAVACAO.MOTIVO}Confirmar a visita.`);
    expect(wrapper.text()).not.toContain(GRAVACAO.QUIS);
  });

  it('em curso, nada de "não deu" nem botão', () => {
    const wrapper = montar(
      { estado: 'nao_deu', em: 100 },
      { encerrada: false }
    );

    expect(wrapper.find('[data-resumo-nao-deu]').exists()).toBe(false);
    expect(wrapper.find('[data-tentar-de-novo]').exists()).toBe(false);
  });
});

// #3759: com o resumo pronto, o que foi dito fica recolhido atrás de "Ver tudo o que foi dito", como na ligação gravada.
describe('FalasAoVivo: com o resumo pronto, as falas ficam recolhidas', () => {
  beforeEach(() => setActivePinia(createPinia()));
  const PRONTO = {
    estado: 'pronto',
    quis: 'Seguro viagem',
    combinado: 'Proposta',
  };

  it('mostra o resumo e "Ver tudo o que foi dito"; o toque abre e fecha as falas', async () => {
    const falas = montar(PRONTO);
    const botao = falas.find('[data-ver-o-que-foi-dito]');

    expect(falas.find('[data-resumo-das-falas]').exists()).toBe(true);
    expect(botao.text()).toBe(GRAVACAO.VER_FALAS);
    expect(botao.attributes('aria-expanded')).toBe('false');
    expect(falas.text()).not.toContain('Quero cotar o seguro.');

    await botao.trigger('click');
    expect(botao.text()).toBe(GRAVACAO.ESCONDER_FALAS);
    expect(botao.attributes('aria-expanded')).toBe('true');
    expect(falas.text()).toContain('Quero cotar o seguro.');
  });

  it('sem o resumo pronto, as falas continuam abertas, com "Tudo o que foi dito"', () => {
    const falas = montar({ estado: 'fazendo' });

    expect(falas.find('[data-ver-o-que-foi-dito]').exists()).toBe(false);
    expect(falas.text()).toContain(CONVERSA.TUDO_O_QUE_FOI_DITO);
    expect(falas.text()).toContain('Quero cotar o seguro.');
  });
});
