import { ref } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import { emitter } from 'shared/helpers/mitt';
import { ESCREVER_PARA_O_CLIENTE } from '../ligacao';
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
  conversa = null,
} = {}) =>
  mount(ResolverDaIa, {
    props: { motivo: 'sem_credito', nome: 'Bia', callId: 31, ...props },
    global: {
      plugins: [
        createStore({
          getters: {
            'agents/getAgents': () => agentes,
            getSelectedChat: () => conversa,
          },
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
      'Só Ana Souza pode colocar crédito'
    );
  });

  it('sem a lista de pessoas, a equipe lê "quem cuida da conta" e a lista é pedida', () => {
    podeColocarChave.value = false;
    const wrapper = montar({ agentes: [] });

    expect(wrapper.get('[data-avise-o-admin]').text()).toContain(
      `Só ${TEXTO.CONVERSA.QUEM_CUIDA_DA_CONTA} pode colocar crédito`
    );
    expect(pedido).toHaveBeenCalled();
  });

  it('com mais de um administrador, o botão diz "Avisar quem cuida da conta" (o aviso vai a todos)', () => {
    podeColocarChave.value = false;
    const wrapper = montar({
      agentes: [
        { role: 'administrator', name: 'Ana Souza' },
        { role: 'administrator', name: 'Rui Lima' },
        { role: 'agent', name: 'Leo' },
      ],
    });

    expect(wrapper.get('[data-avisar-admin]').text()).toBe(
      'Avisar quem cuida da conta'
    );
  });

  it('"Escrever para o cliente" põe a mensagem da agente parada na caixa, em "Responder", sem enviar', async () => {
    const pedida = vi.fn();
    emitter.on(ESCREVER_PARA_O_CLIENTE, pedida);
    const wrapper = montar({
      conversa: { meta: { sender: { name: 'Carla Dias' } } },
    });

    await wrapper.get('[data-escrever-para-o-cliente]').trigger('click');
    expect(pedida).toHaveBeenCalledWith({
      texto:
        'Oi, Carla! Vi que você ligou e não consegui atender agora. Me conta aqui o que você precisa que eu já te respondo.',
    });
    emitter.off(ESCREVER_PARA_O_CLIENTE, pedida);
  });

  it('o contato só com o número: a mensagem começa com "Oi!", sem o número', async () => {
    const pedida = vi.fn();
    emitter.on(ESCREVER_PARA_O_CLIENTE, pedida);
    const wrapper = montar({
      conversa: { meta: { sender: { name: '+55 11 90000-0001' } } },
    });

    await wrapper.get('[data-escrever-para-o-cliente]').trigger('click');
    expect(pedida).toHaveBeenCalledWith({
      texto: TEXTO.CARTAO.RASCUNHO_PARADA_SEM_NOME,
    });
    emitter.off(ESCREVER_PARA_O_CLIENTE, pedida);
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
