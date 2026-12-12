// #3508 — a gravação no cartão da ligação: cada estado leva a um caminho (ouvir, baixar, anotar,
// tentar de novo, trocar a chave ou saber a quem pedir).
import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import ptBR from 'dashboard/i18n/locale/pt_BR/ligacaoNoPainel.json';
import LigacoesWahaAPI from 'dashboard/api/ligacoesWaha';
import { emitter } from 'shared/helpers/mitt';
import GravacaoDaLigacao from '../GravacaoDaLigacao.vue';
import { ANOTAR_LIGACAO, LINK_CREDITO_DA_OPENAI } from '../ligacao';

const push = vi.fn();
const GESTAO_DE_IA = {
  href: '/app/accounts/1/crm/ai-usage',
  meta: { permissions: ['administrator', 'agent', 'crm_view_reports'] },
};
vi.mock('vue-router', () => ({
  useRouter: () => ({ push, resolve: () => GESTAO_DE_IA }),
}));
vi.mock('dashboard/api/ligacoesWaha', () => ({
  default: { resumir: vi.fn() },
}));

withFullI18n('pt_BR');

const TEXTO = ptBR.LIGACAO_NO_PAINEL.GRAVACAO;
const ADMIN = { id: 1, accounts: [{ id: 1, permissions: ['administrator'] }] };
const AGENTE = { id: 2, accounts: [{ id: 1, permissions: ['agent'] }] };

const montar = ({
  call,
  usuario = ADMIN,
  cliente = null,
  quemAtendeu = '',
} = {}) =>
  mount(GravacaoDaLigacao, {
    props: { call, conversationId: 42, hora: '14:02', quemAtendeu },
    global: {
      plugins: [
        createStore({
          getters: {
            getCurrentUser: () => usuario,
            getCurrentAccountId: () => 1,
            getCurrentCustomRoleId: () => null,
            getSelectedChat: () =>
              cliente ? { meta: { sender: { name: cliente } } } : {},
            'agents/getAgents': () => [
              { role: 'administrator', name: 'Ana Souza' },
            ],
            'globalConfig/get': () => ({ installationName: 'Autonom.ia' }),
          },
        }),
      ],
      stubs: {
        AudioDoWhatsapp: {
          props: { semFoto: Boolean },
          template: '<div data-player :data-sem-foto="semFoto" />',
        },
      },
    },
  });

const gravada = (resumo, extras = {}) => ({
  id: 9,
  recordingUrl: 'https://painel.example/ligacao.ogg',
  gravacao: { estado: 'pronta' },
  resumo,
  ...extras,
});

describe('GravacaoDaLigacao', () => {
  beforeEach(() => {
    push.mockClear();
    LigacoesWahaAPI.resumir.mockReset();
  });

  it('pronta: o resumo, o player com Baixar e o que foi dito recolhido', async () => {
    const wrapper = montar({
      call: gravada(
        { estado: 'pronto', quis: 'Mudar o plano.', combinado: 'Proposta.' },
        { falas: [{ t: 7, lado: 'cliente', texto: 'Quero mudar.' }] }
      ),
    });

    expect(wrapper.get('[data-resumo]').text()).toContain('Mudar o plano.');
    expect(wrapper.get('[data-resumo]').text()).toContain(TEXTO.COMBINADO);
    expect(wrapper.find('[data-player]').exists()).toBe(true);
    // #3571: no cartão, o player sem o círculo laranja: só o ▶ e o Baixar.
    expect(wrapper.get('[data-player]').attributes('data-sem-foto')).toBe(
      'true'
    );
    expect(wrapper.get('[data-baixar-gravacao]').attributes('href')).toBe(
      'https://painel.example/ligacao.ogg'
    );
    expect(wrapper.find('[data-falas]').exists()).toBe(false);

    await wrapper.get('[data-ver-falas]').trigger('click');
    expect(wrapper.get('[data-falas]').text()).toContain('Quero mudar.');
  });

  // #3748 (B2): o resumo da ligação feita pela empresa diz o motivo de ter ligado.
  it('o resumo com a marca de motivo: "Motivo:" no lugar de "Pedido:"', () => {
    const wrapper = montar({
      call: gravada(
        { estado: 'pronto', quis: 'Confirmar a visita.', motivo: true },
        { falas: [] }
      ),
    });

    expect(wrapper.get('[data-resumo]').text()).toContain(TEXTO.MOTIVO);
    expect(wrapper.get('[data-resumo]').text()).not.toContain(TEXTO.QUIS);
  });

  describe('o custo na Gestão de IA (#3530)', () => {
    const pronta = () =>
      gravada({ estado: 'pronto', quis: 'Mudar o plano.' }, { falas: [] });
    afterEach(() => {
      window.globalConfig = {};
    });

    it('quem vê os custos da conta tem o link para a Gestão de IA', () => {
      window.globalConfig = {
        CRM_KANBAN_ENABLED: 'true',
        CRM_AI_ENABLED: 'true',
      };
      const wrapper = montar({ call: pronta() });

      const link = wrapper.get('[data-ver-custo]');
      expect(link.attributes('href')).toBe(GESTAO_DE_IA.href);
      expect(link.text()).toContain(TEXTO.VER_CUSTO);
    });

    it('quem não vê os custos não vê nada', () => {
      window.globalConfig = {
        CRM_KANBAN_ENABLED: 'true',
        CRM_AI_ENABLED: 'true',
      };
      const wrapper = montar({ call: pronta(), usuario: AGENTE });

      expect(wrapper.find('[data-ver-custo]').exists()).toBe(false);
    });

    it('sem a IA do CRM ligada, a tela não abriria: sem link', () => {
      window.globalConfig = { CRM_KANBAN_ENABLED: 'true' };
      const wrapper = montar({ call: pronta() });

      expect(wrapper.find('[data-ver-custo]').exists()).toBe(false);
    });
  });

  it('o que foi dito diz o nome de quem falou: o cliente e a agente (#3530)', async () => {
    const wrapper = montar({
      cliente: 'Carlos Pereira',
      quemAtendeu: 'Bia',
      call: gravada(
        { estado: 'pronto', quis: 'Mudar o plano.' },
        {
          falas: [
            { t: 7, lado: 'cliente', texto: 'Quero mudar.' },
            { t: 9, lado: 'atendente', texto: 'Claro, vamos ver.' },
          ],
        }
      ),
    });

    await wrapper.get('[data-ver-falas]').trigger('click');
    const falas = wrapper.get('[data-falas]').text();
    expect(falas).toContain('Carlos:');
    expect(falas).toContain('Bia:');
    expect(falas).not.toContain(TEXTO.CLIENTE);
  });

  it('não gravada: diz que a equipe foi avisada e o Anotar abre a nota começada', async () => {
    const anotada = vi.fn();
    emitter.on(ANOTAR_LIGACAO, anotada);
    const wrapper = montar({
      call: {
        id: 9,
        recordingUrl: null,
        gravacao: { estado: 'nao_gravada', equipeAvisada: true },
      },
    });

    expect(wrapper.text()).toContain(TEXTO.NAO_GRAVADA);
    expect(wrapper.text()).toContain('A equipe da Autonom.ia já foi avisada.');
    await wrapper.get('[data-anotar]').trigger('click');
    expect(anotada).toHaveBeenCalledWith('Combinado na ligação das 14:02: ');
    emitter.off(ANOTAR_LIGACAO, anotada);
  });

  it('não deu: "Tentar de novo" pede o resumo e mostra que está sendo feito', async () => {
    LigacoesWahaAPI.resumir.mockResolvedValue({});
    const wrapper = montar({ call: gravada({ estado: 'nao_deu' }) });

    await wrapper.get('[data-tentar-de-novo]').trigger('click');
    await flushPromises();

    expect(LigacoesWahaAPI.resumir).toHaveBeenCalledWith(9);
    expect(wrapper.text()).toContain(TEXTO.FAZENDO);
  });

  it('o pedido que não sai diz para tocar de novo, sem a palavra erro', async () => {
    LigacoesWahaAPI.resumir.mockRejectedValue(new Error('rede'));
    const wrapper = montar({ call: gravada({ estado: 'nao_deu' }) });

    await wrapper.get('[data-tentar-de-novo]').trigger('click');
    await flushPromises();

    expect(wrapper.text()).toContain(TEXTO.TENTAR_FALHOU);
    expect(wrapper.text().toLowerCase()).not.toContain('erro');
  });

  it('sem chave, quem administra vai para a página da chave e volta para a conversa', async () => {
    const wrapper = montar({ call: gravada({ estado: 'sem_chave' }) });

    expect(wrapper.text()).toContain(TEXTO.SEM_CHAVE_TITULO);
    await wrapper.get('[data-ir-para-a-chave]').trigger('click');

    expect(push).toHaveBeenCalledWith({
      name: 'settings_applications_integration',
      params: { integration_id: 'crm_kanban_ai' },
      query: { voltar: '42' },
    });
  });

  it('sem crédito, o botão abre a cobrança da OpenAI', async () => {
    const abrir = vi.spyOn(window, 'open').mockImplementation(() => null);
    const wrapper = montar({ call: gravada({ estado: 'sem_credito' }) });

    await wrapper.get('[data-ir-para-a-chave]').trigger('click');

    expect(abrir).toHaveBeenCalledWith(
      LINK_CREDITO_DA_OPENAI,
      '_blank',
      'noopener'
    );
    expect(push).not.toHaveBeenCalled();
    abrir.mockRestore();
  });

  it('o atendente sabe a quem pedir, sem botão', () => {
    const wrapper = montar({
      call: gravada({ estado: 'chave_invalida' }),
      usuario: AGENTE,
    });

    expect(wrapper.find('[data-ir-para-a-chave]').exists()).toBe(false);
    expect(wrapper.get('[data-chave-atendente]').text()).toContain('Ana Souza');
  });

  it('depois de "Tentar agora", o estado novo do servidor traz de volta o caminho da chave', async () => {
    LigacoesWahaAPI.resumir.mockResolvedValue({});
    const wrapper = montar({
      call: gravada({ estado: 'sem_credito', em: 100 }),
    });

    await wrapper.get('[data-tentar-agora]').trigger('click');
    await flushPromises();
    expect(wrapper.text()).toContain(TEXTO.FAZENDO);
    expect(wrapper.find('[data-ir-para-a-chave]').exists()).toBe(false);

    await wrapper.setProps({
      call: gravada({ estado: 'sem_credito', em: 160 }),
    });
    expect(wrapper.text()).toContain(TEXTO.SEM_CREDITO_TITULO);
    expect(wrapper.find('[data-ir-para-a-chave]').exists()).toBe(true);
  });

  it('o problema da chave que a conta já resolveu vira "sem resumo", com "Resumir"', async () => {
    LigacoesWahaAPI.resumir.mockResolvedValue({});
    const wrapper = montar({ call: gravada({ estado: 'sem_resumo' }) });

    expect(wrapper.text()).toContain(TEXTO.SEM_RESUMO);
    expect(wrapper.find('[data-ir-para-a-chave]').exists()).toBe(false);
    await wrapper.get('[data-tentar-de-novo]').trigger('click');
    await flushPromises();

    expect(LigacoesWahaAPI.resumir).toHaveBeenCalledWith(9);
    expect(wrapper.text()).toContain(TEXTO.FAZENDO);
  });
});
