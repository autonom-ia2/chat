import { ref } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import ptBR from 'dashboard/i18n/locale/pt_BR/ligacaoNoPainel.json';
import LigacoesWahaAPI from 'dashboard/api/ligacoesWaha';
import ResolverDaIa from '../ResolverDaIa.vue';

// #3530: na ligação que a agente de IA não pôde atender, todo mundo tem "Escrever para o cliente" com a mensagem pronta;
// quem administra tem o caminho e lê que a agente volta sozinha; a equipe lê quem resolve, pelo nome.
const podeColocarChave = ref(true);
const resolverAChave = vi.fn();
vi.mock(
  'dashboard/routes/dashboard/autonomia/agentes/composables/usePermissoesDaJornada',
  () => ({ usePermissoesDaJornada: () => ({ podeColocarChave }) })
);
vi.mock(
  'dashboard/routes/dashboard/autonomia/agentes/composables/useLigacoesDoAgente',
  () => ({ useCaminhosDasLigacoes: () => ({ resolverAChave }) })
);

vi.mock('dashboard/api/ligacoesWaha', () => ({
  default: { avisarAdmin: vi.fn() },
}));

withFullI18n('pt_BR');

const TEXTO = ptBR.LIGACAO_NO_PAINEL;

const pedido = vi.fn();
const montar = ({
  agentes = [{ role: 'administrator', name: 'Ana Souza' }],
  props = {},
} = {}) =>
  mount(ResolverDaIa, {
    props: { motivo: 'sem_credito', nome: 'Bia', callId: 31, ...props },
    global: {
      plugins: [
        createStore({
          getters: { 'agents/getAgents': () => agentes },
          actions: { 'agents/get': pedido },
        }),
      ],
    },
  });

describe('ResolverDaIa', () => {
  it('quem administra tem o botão que resolve e lê que a agente volta sozinha', async () => {
    podeColocarChave.value = true;
    const wrapper = montar();

    await wrapper.get('[data-resolver-da-ia]').trigger('click');
    expect(resolverAChave).toHaveBeenCalledWith('sem_credito');
    expect(wrapper.get('[data-depois-volta]').text()).toContain(
      'Bia volta a atender as ligações'
    );
    expect(wrapper.find('[data-avise-o-admin]').exists()).toBe(false);
  });

  it('a equipe não fica sem caminho: lê quem resolve, pelo nome', () => {
    podeColocarChave.value = false;
    const wrapper = montar();

    expect(wrapper.find('[data-resolver-da-ia]').exists()).toBe(false);
    expect(wrapper.get('[data-avise-o-admin]').text()).toContain(
      'Só Ana Souza, que cuida da conta, pode colocar crédito'
    );
  });

  it('sem a lista de pessoas, a equipe lê "o administrador da conta" e a lista é pedida', () => {
    podeColocarChave.value = false;
    const wrapper = montar({ agentes: [] });

    expect(wrapper.get('[data-avise-o-admin]').text()).toContain(
      TEXTO.GRAVACAO.QUEM_ADMINISTRA
    );
    expect(pedido).toHaveBeenCalled();
  });

  it('"Escrever para o cliente" põe a mensagem pronta na caixa de escrever, sem enviar', async () => {
    const inserida = vi.fn();
    emitter.on(BUS_EVENTS.INSERT_INTO_RICH_EDITOR, inserida);
    const wrapper = montar();

    await wrapper.get('[data-escrever-para-o-cliente]').trigger('click');
    expect(inserida).toHaveBeenCalledWith(TEXTO.CARTAO.RASCUNHO_PERDIDA);
    emitter.off(BUS_EVENTS.INSERT_INTO_RICH_EDITOR, inserida);
  });

  describe('"Avisar" quem administra (#3530)', () => {
    beforeEach(() => {
      podeColocarChave.value = false;
      LigacoesWahaAPI.avisarAdmin.mockReset();
    });

    it('o toque avisa pelo servidor e o botão dá lugar a "Avisamos Ana Souza"', async () => {
      LigacoesWahaAPI.avisarAdmin.mockResolvedValue({
        data: { avisado: true },
      });
      const wrapper = montar();
      const botao = () => wrapper.get('[data-avisar-admin]');

      expect(botao().text()).toContain('Avisar Ana Souza');
      await botao().trigger('click');
      await flushPromises();

      expect(LigacoesWahaAPI.avisarAdmin).toHaveBeenCalledWith(31);
      expect(wrapper.find('[data-avisar-admin]').exists()).toBe(false);
      expect(wrapper.get('[data-avisamos]').text()).toContain(
        'Avisamos Ana Souza'
      );
    });

    it('já avisado por alguém, abre com a confirmação "Avisamos", sem botão', async () => {
      const wrapper = montar({ props: { avisado: true } });

      expect(wrapper.find('[data-avisar-admin]').exists()).toBe(false);
      expect(wrapper.get('[data-avisamos]').text()).toContain(
        'Avisamos Ana Souza'
      );
      expect(LigacoesWahaAPI.avisarAdmin).not.toHaveBeenCalled();
    });

    it('sem resposta boa, diz o que fazer e deixa tentar de novo', async () => {
      LigacoesWahaAPI.avisarAdmin.mockRejectedValue(new Error('rede'));
      const wrapper = montar();

      await wrapper.get('[data-avisar-admin]').trigger('click');
      await flushPromises();

      expect(wrapper.get('[data-aviso-falhou]').text()).toContain(
        'Não deu para avisar Ana Souza agora'
      );
      expect(wrapper.get('[data-avisar-admin]').text()).toContain(
        'Avisar Ana Souza'
      );
    });

    it('quem administra não vê o botão: tem o caminho para resolver', () => {
      podeColocarChave.value = true;
      expect(montar().find('[data-avisar-admin]').exists()).toBe(false);
    });
  });
});
