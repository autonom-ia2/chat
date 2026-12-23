import { mount, flushPromises } from '@vue/test-utils';
import QuemAtende from '../QuemAtende.vue';
import InboxMembersAPI from 'dashboard/api/inboxMembers';
import QuemAtendeAPI from 'dashboard/api/autonomia/quemAtende';
import AgentBotsAPI from 'dashboard/api/agentBots';
import InboxesAPI from 'dashboard/api/inboxes';
import assignmentPoliciesAPI from 'dashboard/api/assignmentPolicies';
import { relerNasTelas } from 'dashboard/components/autonomia/guide/contaMudou';
import { PAUSA_MS } from '../useSalvarNaHora';
import { NOVA_TENTATIVA_MS } from '../useCarga';
import { CANAL, EU, BRUNO, CARLA, criarLoja, global } from './apoio';

// #3669 — a parte Quem atende: quem responde primeiro (piloto e robôs), as pessoas do canal e a divisão automática.

vi.mock('vue-i18n', async () => {
  const { traduzir } = await import('./apoio');
  return { useI18n: () => ({ t: traduzir, locale: { value: 'pt_BR' } }) };
});
// As guardas de sair da parte (#3766): o teste chama a que o cartão registrou, como o roteador faria.
const { guardas } = vi.hoisted(() => ({ guardas: {} }));
vi.mock('vue-router', () => ({
  onBeforeRouteLeave: guarda => {
    guardas.sair = guarda;
  },
  onBeforeRouteUpdate: guarda => {
    guardas.trocar = guarda;
  },
  useRoute: () => ({ params: { accountId: '7' }, query: {} }),
  useRouter: () => ({
    push: vi.fn(),
    resolve: to => ({ meta: { permissions: [to.name] } }),
  }),
}));
const { permissoes, rotasAbertas } = vi.hoisted(() => ({
  permissoes: new Set(),
  rotasAbertas: new Set(),
}));
vi.mock('dashboard/composables/useCanManage', async () => {
  const { computed } = await import('vue');
  return {
    usePermissionGranted: chave => computed(() => permissoes.has(chave)),
  };
});
vi.mock('dashboard/components-next/sidebar/fork/usePodeAbrir', () => ({
  usePodeAbrir: () => ({ podeAbrir: to => rotasAbertas.has(to.name) }),
}));
vi.mock('dashboard/composables/useConfig', () => ({
  useConfig: () => ({ isEnterprise: true }),
}));
vi.mock('dashboard/api/inboxMembers', () => ({
  default: { show: vi.fn(), update: vi.fn() },
}));
vi.mock('dashboard/api/autonomia/quemAtende', () => ({
  default: { daCaixa: vi.fn(), trocar: vi.fn() },
}));
vi.mock('dashboard/api/agentBots', () => ({ default: { get: vi.fn() } }));
vi.mock('dashboard/api/inboxes', () => ({
  default: { getAgentBot: vi.fn(), setAgentBot: vi.fn() },
}));
vi.mock('dashboard/api/assignmentPolicies', () => ({
  default: { getInboxPolicy: vi.fn() },
}));

const BIA = { tipo: 'plataforma', id: 9, name: 'Bia', papel: 'porta' };
const LEO = { tipo: 'plataforma', id: 10, name: 'Leo', recusa: null };
const leitura = (agentes = [BIA], opcoes = [LEO]) => ({
  data: { agentes, primeiro: agentes[0] || null, opcoes },
});

const estado = {};
const atualizar = vi.fn();
// Desmontados no fim de cada teste: o aviso de fechar a aba de um teste não vaza para o seguinte.
const montados = [];
const montar = async (canal = CANAL, extra = {}) => {
  const wrapper = mount(QuemAtende, {
    ...extra,
    props: { inbox: canal },
    global: global(criarLoja(estado, { 'inboxes/updateInbox': atualizar })),
  });
  montados.push(wrapper);
  await flushPromises();
  return wrapper;
};
const caixa = (wrapper, id) =>
  wrapper.find(`[data-pessoa="${id}"] input[type="checkbox"]`);
const modo = (wrapper, chave) =>
  wrapper.find(`[data-modo="${chave}"] input[type="radio"]`);
const opcao = (wrapper, chave) =>
  wrapper.find(`[data-opcao="${chave}"] input[type="radio"]`);
const esperarPausa = async () => {
  vi.advanceTimersByTime(PAUSA_MS);
  await flushPromises();
};

describe('Quem atende (canal conectado)', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    Object.assign(estado, {
      flags: ['agent_bots'],
      piloto: true,
      equipe: [EU, BRUNO, CARLA],
      equipeChega: true,
    });
    permissoes.clear();
    permissoes.add('inbox_manage').add('autonomia_manage');
    rotasAbertas.clear();
    ['autonomia_agent_panel', 'agent_list', 'assignment_policy_index'].forEach(
      nome => rotasAbertas.add(nome)
    );
    atualizar.mockReset();
    InboxMembersAPI.show.mockReset();
    InboxMembersAPI.show.mockResolvedValue({
      data: { payload: [{ id: EU.id }, { id: BRUNO.id }] },
    });
    InboxMembersAPI.update.mockReset();
    InboxMembersAPI.update.mockResolvedValue({});
    QuemAtendeAPI.daCaixa.mockReset();
    QuemAtendeAPI.daCaixa.mockResolvedValue(leitura());
    QuemAtendeAPI.trocar.mockReset();
    AgentBotsAPI.get.mockReset();
    InboxesAPI.getAgentBot.mockReset();
    InboxesAPI.setAgentBot.mockReset();
    assignmentPoliciesAPI.getInboxPolicy.mockReset();
  });
  afterEach(() => {
    montados.splice(0).forEach(wrapper => wrapper.unmount());
    vi.useRealTimers();
    document.body.innerHTML = '';
  });

  describe('Quem responde primeiro', () => {
    it('abre com a resposta: agente de IA e equipe marcado, o nome do agente e a lista recolhida', async () => {
      const wrapper = await montar();
      expect(modo(wrapper, 'ia').element.checked).toBe(true);
      expect(wrapper.find('[data-modo="ia"]').text()).toContain(
        'Bia responde na hora e passa para a equipe quando precisa.'
      );
      expect(wrapper.find('[data-agente-nome]').text()).toBe('Bia');
      const lista = wrapper.find('[data-opcoes]').element.parentElement;
      expect(lista.style.display).toBe('none');
      await wrapper.find('[data-trocar-agente]').trigger('click');
      expect(lista.style.display).toBe('');
      expect(opcao(wrapper, 'plataforma:9').element.checked).toBe(true);
      expect(wrapper.find('[data-opcao="plataforma:10"]').text()).toBe('Leo');
      expect(wrapper.find('[data-abrir-agente]').text()).toBe('Abrir Bia');
    });

    it('só a equipe e de volta: um toque volta ao último agente, sem escolher de novo', async () => {
      QuemAtendeAPI.trocar
        .mockResolvedValueOnce(leitura([], [BIA, LEO]))
        .mockResolvedValueOnce(leitura());
      const wrapper = await montar();
      await modo(wrapper, 'equipe').trigger('change');
      await esperarPausa();
      expect(QuemAtendeAPI.trocar).toHaveBeenLastCalledWith(42, null);
      expect(modo(wrapper, 'equipe').element.checked).toBe(true);
      await modo(wrapper, 'ia').trigger('change');
      await esperarPausa();
      expect(QuemAtendeAPI.trocar).toHaveBeenLastCalledWith(42, {
        tipo: 'plataforma',
        id: 9,
      });
    });

    it('sem agente anterior e com vários livres: a lista abre para escolher qual', async () => {
      QuemAtendeAPI.daCaixa.mockResolvedValue(leitura([], [BIA, LEO]));
      QuemAtendeAPI.trocar.mockResolvedValueOnce(
        leitura([{ ...LEO, papel: 'porta' }], [BIA])
      );
      const wrapper = await montar();
      expect(modo(wrapper, 'equipe').element.checked).toBe(true);
      // Como no navegador: o toque marca o rádio antes do change.
      modo(wrapper, 'ia').element.checked = true;
      await modo(wrapper, 'ia').trigger('change');
      await flushPromises();
      expect(QuemAtendeAPI.trocar).not.toHaveBeenCalled();
      expect(wrapper.find('[data-agente-nome]').text()).toBe(
        'Escolha o agente de IA'
      );
      // O bloco do agente aparece com a lista, mesmo com "Só a equipe" ainda valendo.
      expect(wrapper.find('[data-agente]').element.style.display).toBe('');
      // Ainda não vale: o bloco do agente não fica marcado e diz o que falta.
      expect(modo(wrapper, 'ia').element.checked).toBe(false);
      expect(modo(wrapper, 'equipe').element.checked).toBe(true);
      expect(wrapper.find('[data-modo="ia"]').text()).toContain(
        'Falta escolher qual agente.'
      );
      expect(
        wrapper.find('[data-opcoes]').element.parentElement.style.display
      ).toBe('');
      await opcao(wrapper, 'plataforma:10').trigger('change');
      await esperarPausa();
      expect(QuemAtendeAPI.trocar).toHaveBeenCalledWith(42, {
        tipo: 'plataforma',
        id: 10,
      });
    });

    it('um agente só: no lugar de Trocar, o link direto para ele', async () => {
      QuemAtendeAPI.daCaixa.mockResolvedValue(
        leitura([{ ...BIA, papel: 'porta' }], [])
      );
      const wrapper = await montar();
      expect(wrapper.find('[data-trocar-agente]').exists()).toBe(false);
      expect(wrapper.find('[data-abrir-agente]').text()).toContain('Abrir Bia');
    });

    it('sem agente anterior e um só livre: o toque já escolhe ele', async () => {
      QuemAtendeAPI.daCaixa.mockResolvedValue(leitura([], [LEO]));
      QuemAtendeAPI.trocar.mockResolvedValueOnce(
        leitura([{ ...LEO, papel: 'porta' }], [])
      );
      const wrapper = await montar();
      await modo(wrapper, 'ia').trigger('change');
      await esperarPausa();
      expect(QuemAtendeAPI.trocar).toHaveBeenCalledWith(42, {
        tipo: 'plataforma',
        id: 10,
      });
    });

    it('escolher salva na hora, depois da pausa, e Desfazer volta como estava', async () => {
      QuemAtendeAPI.trocar
        .mockResolvedValueOnce(leitura([], [BIA, LEO]))
        .mockResolvedValueOnce(leitura());
      const wrapper = await montar();
      await opcao(wrapper, 'ninguem').trigger('change');
      expect(QuemAtendeAPI.trocar).not.toHaveBeenCalled();
      await esperarPausa();
      expect(QuemAtendeAPI.trocar).toHaveBeenCalledWith(42, null);
      expect(wrapper.find('[data-salvo-desfazer]').text()).toContain(
        'Salvo. Agora só a equipe responde aqui.'
      );

      await wrapper.find('[data-desfazer]').trigger('click');
      await flushPromises();
      expect(QuemAtendeAPI.trocar).toHaveBeenLastCalledWith(42, {
        tipo: 'plataforma',
        id: 9,
      });
      expect(wrapper.find('[data-salvo-desfazer]').text()).toContain(
        'Desfeito'
      );
      expect(opcao(wrapper, 'plataforma:9').element.checked).toBe(true);
    });

    it('não salvou: a escolha continua na tela e Tentar de novo grava de novo', async () => {
      QuemAtendeAPI.trocar
        .mockRejectedValueOnce(new Error('rede'))
        .mockResolvedValueOnce(leitura([LEO], [BIA]));
      const wrapper = await montar();
      await opcao(wrapper, 'plataforma:10').trigger('change');
      await esperarPausa();
      expect(wrapper.find('[data-nao-salvou]').text()).toContain(
        'Não deu para salvar'
      );
      expect(opcao(wrapper, 'plataforma:10').element.checked).toBe(true);
      await wrapper.find('[data-tentar-de-novo]').trigger('click');
      await flushPromises();
      expect(QuemAtendeAPI.trocar).toHaveBeenCalledTimes(2);
      expect(wrapper.find('[data-nao-salvou]').exists()).toBe(false);
    });

    it('a recusa do servidor aparece na opção, antes do toque, e a opção trava', async () => {
      QuemAtendeAPI.daCaixa.mockResolvedValue(
        leitura([BIA], [{ ...LEO, recusa: 'agente_parado' }])
      );
      const wrapper = await montar();
      expect(wrapper.find('[data-opcao="plataforma:10"]').text()).toContain(
        'Está desligado. Ligue o agente'
      );
      expect(opcao(wrapper, 'plataforma:10').element.disabled).toBe(true);
      // A recusa tem saída: abrir o agente para ligar.
      expect(
        wrapper
          .find('[data-opcao="plataforma:10"] [data-saida-da-recusa]')
          .text()
      ).toBe('Abrir Leo');
    });

    it('recusa na hora da troca: diz o motivo e volta a marcar quem atende', async () => {
      QuemAtendeAPI.trocar.mockRejectedValueOnce({
        response: { status: 422, data: { code: 'agente_rascunho' } },
      });
      const wrapper = await montar();
      await opcao(wrapper, 'plataforma:10').trigger('change');
      await esperarPausa();
      // O aviso diz o que ficou valendo; o motivo e a saída ficam na opção recusada.
      expect(wrapper.find('[data-recusa]').text()).toContain(
        'Não deu para trocar para Leo.'
      );
      expect(wrapper.find('[data-recusa]').text()).toContain(
        'Bia continua respondendo aqui.'
      );
      // A lista abre sozinha para o motivo aparecer.
      expect(
        wrapper.find('[data-opcoes]').element.parentElement.style.display
      ).toBe('');
      expect(wrapper.find('[data-opcao="plataforma:10"]').text()).toContain(
        'Ainda em criação.'
      );
      // A saída fica na opção aberta; o aviso não repete o botão.
      expect(
        wrapper
          .find('[data-opcao="plataforma:10"] [data-saida-da-recusa]')
          .text()
      ).toContain('Terminar de criar');
      expect(wrapper.find('[data-saida-da-troca]').exists()).toBe(false);
      expect(opcao(wrapper, 'plataforma:9').element.checked).toBe(true);
      // A opção recusada fica travada, com a mesma saída, para não tocar de novo e ouvir o mesmo não.
      expect(opcao(wrapper, 'plataforma:10').element.disabled).toBe(true);
    });

    it('recusa vindo de "Só a equipe": o motivo e a lista continuam à vista', async () => {
      QuemAtendeAPI.daCaixa.mockResolvedValue(leitura([], [BIA, LEO]));
      QuemAtendeAPI.trocar.mockRejectedValueOnce({
        response: { status: 422, data: { code: 'agente_parado' } },
      });
      const wrapper = await montar();
      await modo(wrapper, 'ia').trigger('change');
      await flushPromises();
      await opcao(wrapper, 'plataforma:10').trigger('change');
      await esperarPausa();
      // Continua valendo só a equipe, e o bloco do agente segue aberto com o motivo e a saída.
      expect(modo(wrapper, 'equipe').element.checked).toBe(true);
      expect(wrapper.find('[data-agente]').element.style.display).toBe('');
      expect(wrapper.find('[data-modo="ia"]').text()).toContain(
        'Falta escolher qual agente.'
      );
      expect(wrapper.find('[data-opcao="plataforma:10"]').text()).toContain(
        'Está desligado.'
      );
      expect(
        wrapper
          .find('[data-opcao="plataforma:10"] [data-saida-da-recusa]')
          .exists()
      ).toBe(true);
      // O aviso de baixo já diz quem continua: o cartão não repete.
      expect(wrapper.find('[data-modo="ia"]').text()).not.toContain('Até lá');
      expect(wrapper.find('[data-recusa]').text()).toContain(
        'A equipe continua respondendo aqui.'
      );
      // Desistiu: o aviso da recusa sai junto com a lista.
      await modo(wrapper, 'equipe').trigger('click');
      await flushPromises();
      expect(wrapper.find('[data-recusa]').exists()).toBe(false);
    });

    it('depois da recusa: tocar no agente de IA escolhe o livre e tira o "falta escolher"', async () => {
      QuemAtendeAPI.daCaixa.mockResolvedValue(leitura([], [BIA, LEO]));
      QuemAtendeAPI.trocar
        .mockRejectedValueOnce({
          response: { status: 422, data: { code: 'agente_parado' } },
        })
        .mockResolvedValueOnce(leitura([BIA], [LEO]));
      const wrapper = await montar();
      await modo(wrapper, 'ia').trigger('change');
      await flushPromises();
      await opcao(wrapper, 'plataforma:10').trigger('change');
      await esperarPausa();
      await modo(wrapper, 'ia').trigger('change');
      await esperarPausa();
      expect(QuemAtendeAPI.trocar).toHaveBeenLastCalledWith(42, {
        tipo: 'plataforma',
        id: 9,
      });
      expect(modo(wrapper, 'ia').element.checked).toBe(true);
      expect(wrapper.find('[data-modo="ia"]').text()).not.toContain(
        'Falta escolher qual agente.'
      );
    });

    it('recusa que chega depois de outra escolha não reabre a escolha', async () => {
      QuemAtendeAPI.daCaixa.mockResolvedValue(leitura([], [BIA, LEO]));
      let recusar;
      QuemAtendeAPI.trocar
        .mockReturnValueOnce(
          new Promise((_, rejeitar) => {
            recusar = rejeitar;
          })
        )
        .mockResolvedValueOnce(leitura([BIA], [LEO]));
      const wrapper = await montar();
      await modo(wrapper, 'ia').trigger('change');
      await flushPromises();
      await opcao(wrapper, 'plataforma:10').trigger('change');
      await esperarPausa();
      // Enquanto o Leo espera a resposta, a pessoa troca para a Bia.
      await opcao(wrapper, 'plataforma:9').trigger('change');
      recusar({ response: { status: 422, data: { code: 'agente_parado' } } });
      await flushPromises();
      await esperarPausa();
      expect(QuemAtendeAPI.trocar).toHaveBeenLastCalledWith(42, {
        tipo: 'plataforma',
        id: 9,
      });
      expect(modo(wrapper, 'ia').element.checked).toBe(true);
      expect(wrapper.find('[data-modo="ia"]').text()).not.toContain(
        'Falta escolher qual agente.'
      );
    });

    it('recusa: o foco vai para a opção livre só se a pessoa ainda estava na lista', async () => {
      // Um terceiro livre, para a segunda recusa ainda ter para onde levar o foco.
      const ZE = { tipo: 'plataforma', id: 11, name: 'Zé', recusa: null };
      QuemAtendeAPI.daCaixa.mockResolvedValue(leitura([], [BIA, LEO, ZE]));
      const recusa = {
        response: { status: 422, data: { code: 'agente_parado' } },
      };
      QuemAtendeAPI.trocar
        .mockRejectedValueOnce(recusa)
        .mockRejectedValueOnce(recusa);
      const wrapper = await montar(CANAL, { attachTo: document.body });
      await modo(wrapper, 'ia').trigger('change');
      await flushPromises();
      // Ainda na lista: o foco passa do Leo, que travou, para a Bia.
      opcao(wrapper, 'plataforma:10').element.focus();
      await opcao(wrapper, 'plataforma:10').trigger('change');
      await esperarPausa();
      expect(document.activeElement).toBe(
        opcao(wrapper, 'plataforma:9').element
      );
      // Já foi mexer nas pessoas: a recusa não puxa o foco de volta.
      await opcao(wrapper, 'plataforma:9').trigger('change');
      caixa(wrapper, BRUNO.id).element.focus();
      await esperarPausa();
      expect(document.activeElement).toBe(caixa(wrapper, BRUNO.id).element);
      wrapper.unmount();
    });

    it('falta escolher qual agente: tocar em "Só a equipe" de novo desiste', async () => {
      QuemAtendeAPI.daCaixa.mockResolvedValue(leitura([], [BIA, LEO]));
      const wrapper = await montar();
      await modo(wrapper, 'ia').trigger('change');
      await flushPromises();
      expect(wrapper.find('[data-agente]').element.style.display).toBe('');
      // Clique de verdade no rádio já marcado: não há change.
      await modo(wrapper, 'equipe').trigger('click');
      await flushPromises();
      expect(wrapper.find('[data-agente]').element.style.display).toBe('none');
      expect(wrapper.find('[data-modo="ia"]').text()).not.toContain(
        'Falta escolher qual agente.'
      );
      expect(QuemAtendeAPI.trocar).not.toHaveBeenCalled();
    });

    it('recusa guardada sai quando chega uma leitura nova do servidor', async () => {
      QuemAtendeAPI.trocar
        .mockRejectedValueOnce({
          response: { status: 422, data: { code: 'agente_parado' } },
        })
        .mockResolvedValueOnce(leitura([], [BIA, LEO]));
      const wrapper = await montar();
      await opcao(wrapper, 'plataforma:10').trigger('change');
      await esperarPausa();
      expect(opcao(wrapper, 'plataforma:10').element.disabled).toBe(true);
      // Outra troca dá certo; a leitura nova traz o Leo sem recusa (foi ligado em outra aba).
      await opcao(wrapper, 'ninguem').trigger('change');
      await esperarPausa();
      expect(opcao(wrapper, 'plataforma:10').element.disabled).toBe(false);
    });

    it('a escolha mais nova não pula para trás quando a anterior responde', async () => {
      let responder;
      QuemAtendeAPI.trocar
        .mockImplementationOnce(
          () =>
            new Promise(resolve => {
              responder = resolve;
            })
        )
        .mockResolvedValueOnce(leitura([], [BIA, LEO]));
      const wrapper = await montar();
      await opcao(wrapper, 'plataforma:10').trigger('change');
      await esperarPausa();
      await opcao(wrapper, 'ninguem').trigger('change');
      await esperarPausa();
      responder(leitura([{ ...LEO, papel: 'porta' }], [BIA]));
      // Na fila: a opção não volta para o Leo enquanto "só as pessoas" espera a vez.
      expect(opcao(wrapper, 'ninguem').element.checked).toBe(true);
      await flushPromises();
      expect(QuemAtendeAPI.trocar).toHaveBeenLastCalledWith(42, null);
      expect(opcao(wrapper, 'ninguem').element.checked).toBe(true);
    });

    it('a opção que sumiu da lista no meio não vira só as pessoas', async () => {
      let responder;
      QuemAtendeAPI.trocar.mockImplementationOnce(
        () =>
          new Promise(resolve => {
            responder = resolve;
          })
      );
      const wrapper = await montar();
      await opcao(wrapper, 'ninguem').trigger('change');
      await esperarPausa();
      await opcao(wrapper, 'plataforma:10').trigger('change');
      await esperarPausa();
      // A resposta da primeira troca já não traz o Leo.
      responder(leitura([], [BIA]));
      await flushPromises();
      expect(QuemAtendeAPI.trocar).toHaveBeenCalledTimes(1);
      expect(wrapper.find('[data-nao-salvou]').exists()).toBe(true);
    });

    it('sem agente de IA na conta: o caminho para criar um (tela 78)', async () => {
      rotasAbertas.add('autonomia_agents_builder');
      QuemAtendeAPI.daCaixa.mockResolvedValue(leitura([], []));
      const wrapper = await montar();
      expect(wrapper.find('[data-sem-ia]').text()).toContain(
        'Você ainda não tem um agente de IA'
      );
      expect(wrapper.find('[data-criar-agente]').exists()).toBe(true);
      expect(wrapper.find('[data-opcoes]').exists()).toBe(false);
    });

    it('sem autonomia_manage, não troca um agente da plataforma e diz com quem falar', async () => {
      permissoes.delete('autonomia_manage');
      const wrapper = await montar();
      expect(opcao(wrapper, 'plataforma:9').element.disabled).toBe(true);
      expect(wrapper.find('[data-so-quem-cuida]').exists()).toBe(true);
    });

    it('conta sem o piloto: os robôs da conta, com a mesma escolha que salva na hora', async () => {
      estado.piloto = false;
      AgentBotsAPI.get.mockResolvedValue({
        data: [
          { id: 5, name: 'Robô Vendas' },
          { id: 6, name: 'Robô Suporte' },
        ],
      });
      InboxesAPI.getAgentBot.mockResolvedValue({
        data: { agent_bot: { id: 5 } },
      });
      InboxesAPI.setAgentBot.mockResolvedValue({});
      const wrapper = await montar();
      expect(opcao(wrapper, 'webhook:5').element.checked).toBe(true);
      await opcao(wrapper, 'webhook:6').trigger('change');
      await esperarPausa();
      expect(InboxesAPI.setAgentBot).toHaveBeenCalledWith(42, 6);
      await opcao(wrapper, 'ninguem').trigger('change');
      await esperarPausa();
      expect(InboxesAPI.setAgentBot).toHaveBeenLastCalledWith(42, null);
    });

    it('sem a flag de robôs, o cartão não aparece', async () => {
      estado.flags = [];
      const wrapper = await montar();
      expect(wrapper.find('[data-quem-responde-primeiro]').exists()).toBe(
        false
      );
      expect(wrapper.find('[data-pessoas-do-canal]').exists()).toBe(true);
    });

    it('os dois cartões não abriram: um aviso só, e Carregar agora recarrega os dois', async () => {
      QuemAtendeAPI.daCaixa.mockRejectedValueOnce(new Error('rede'));
      InboxMembersAPI.show.mockRejectedValueOnce(new Error('rede'));
      const wrapper = await montar();
      expect(wrapper.findAll('[data-nao-carregou]')).toHaveLength(1);
      expect(wrapper.find('[data-nao-abriu]').text()).toContain(
        'Não deu para abrir quem atende agora'
      );
      await wrapper
        .find('[data-nao-abriu] [data-carregar-agora]')
        .trigger('click');
      await flushPromises();
      expect(QuemAtendeAPI.daCaixa).toHaveBeenCalledTimes(2);
      expect(InboxMembersAPI.show).toHaveBeenCalledTimes(2);
      expect(wrapper.find('[data-nao-carregou]').exists()).toBe(false);
      expect(wrapper.find('[data-opcoes]').exists()).toBe(true);
    });

    it('os dois sem acesso: o aviso único não promete tentar de novo sozinho', async () => {
      const semAcesso = { response: { status: 403 } };
      QuemAtendeAPI.daCaixa.mockRejectedValueOnce(semAcesso);
      InboxMembersAPI.show.mockRejectedValueOnce(semAcesso);
      const wrapper = await montar();
      const aviso = wrapper.find('[data-nao-abriu]').text();
      expect(aviso).not.toContain('Tentamos de novo sozinhos');
      expect(aviso).toContain('Carregar agora');
    });

    it('o aviso único fica na tela enquanto tenta de novo sozinho', async () => {
      QuemAtendeAPI.daCaixa
        .mockRejectedValueOnce(new Error('rede'))
        .mockReturnValueOnce(new Promise(() => {}));
      InboxMembersAPI.show
        .mockRejectedValueOnce(new Error('rede'))
        .mockReturnValueOnce(new Promise(() => {}));
      const wrapper = await montar();
      expect(wrapper.find('[data-nao-abriu]').exists()).toBe(true);
      vi.advanceTimersByTime(NOVA_TENTATIVA_MS);
      await flushPromises();
      expect(QuemAtendeAPI.daCaixa).toHaveBeenCalledTimes(2);
      expect(wrapper.find('[data-nao-abriu]').exists()).toBe(true);
    });

    it('não abriu: tenta de novo sozinho em 10 segundos e oferece Carregar agora', async () => {
      QuemAtendeAPI.daCaixa.mockRejectedValueOnce(new Error('rede'));
      const wrapper = await montar();
      const cartao = wrapper.find('[data-quem-responde-primeiro]');
      expect(cartao.find('[data-nao-carregou]').text()).toContain(
        'Tentamos de novo sozinhos em 10 segundos'
      );
      vi.advanceTimersByTime(NOVA_TENTATIVA_MS);
      await flushPromises();
      expect(QuemAtendeAPI.daCaixa).toHaveBeenCalledTimes(2);
      expect(cartao.find('[data-opcoes]').exists()).toBe(true);
    });
  });

  describe('Pessoas da equipe neste canal', () => {
    it('lista a equipe em ordem, marca quem atende hoje e mostra quem está online', async () => {
      const wrapper = await montar();
      const nomes = wrapper.findAll('[data-pessoa]').map(linha => linha.text());
      expect(nomes[0]).toContain('Ana Souza');
      expect(nomes[0]).toContain('Administrador · você');
      expect(nomes[2]).toContain('Atendente');
      expect(caixa(wrapper, EU.id).element.checked).toBe(true);
      expect(caixa(wrapper, CARLA.id).element.checked).toBe(false);
      expect(
        wrapper.find(`[data-pessoa="${CARLA.id}"] [data-status]`).text()
      ).toBe('Ausente');
    });

    it('fechada, a linha diz quem está marcado; com a lista mudada, fica aberta', async () => {
      const wrapper = await montar();
      const linha = wrapper.find('[data-pessoas-do-canal]');
      expect(linha.find('[data-resumo]').text()).toBe('Ana Souza e Bruno Lima');
      const detalhe = linha.find('[data-detalhe]').element;
      // Marcado na tela e ainda não salvo: o resumo diz isso.
      await caixa(wrapper, CARLA.id).setValue(true);
      expect(linha.find('[data-resumo]').text()).toBe(
        'Todas as 3 pessoas da equipe · ainda não salvo'
      );
      await caixa(wrapper, CARLA.id).setValue(false);
      expect(detalhe.style.display).toBe('none');
      await linha.find('[data-abrir-linha]').trigger('click');
      expect(detalhe.style.display).toBe('');
      await caixa(wrapper, CARLA.id).setValue(true);
      await linha.find('[data-abrir-linha]').trigger('click');
      expect(detalhe.style.display).toBe('');
    });

    it('o Guia tirou alguém no meio da escolha: salvar não devolve o acesso (#4084)', async () => {
      const wrapper = await montar();
      await caixa(wrapper, CARLA.id).setValue(true);
      InboxMembersAPI.show.mockResolvedValue({
        data: { payload: [{ id: EU.id }] },
      });
      relerNasTelas(['inbox_members']);
      await flushPromises();
      await wrapper.find('[data-salvar-pessoas]').trigger('click');
      await flushPromises();
      expect(InboxMembersAPI.update).toHaveBeenCalledWith({
        inboxId: CANAL.id,
        agentList: [EU.id, CARLA.id],
      });
    });

    it('salvar antes de a releitura chegar também respeita quem o Guia incluiu (#4084)', async () => {
      const wrapper = await montar();
      await caixa(wrapper, BRUNO.id).setValue(false);
      InboxMembersAPI.show.mockResolvedValue({
        data: { payload: [EU, BRUNO, CARLA].map(({ id }) => ({ id })) },
      });
      await wrapper.find('[data-salvar-pessoas]').trigger('click');
      await flushPromises();
      expect(InboxMembersAPI.update).toHaveBeenCalledWith({
        inboxId: CANAL.id,
        agentList: [EU.id, CARLA.id],
      });
    });

    it('salva no botão do cartão e diz Salvo', async () => {
      const wrapper = await montar();
      // Sem mudança, não há o que salvar: o botão não aparece.
      expect(wrapper.find('[data-salvar-pessoas]').exists()).toBe(false);
      await caixa(wrapper, CARLA.id).setValue(true);
      expect(wrapper.find('[data-falta-salvar]').exists()).toBe(true);
      await wrapper.find('[data-salvar-pessoas]').trigger('click');
      await flushPromises();
      expect(InboxMembersAPI.update).toHaveBeenCalledWith({
        inboxId: 42,
        agentList: [EU.id, BRUNO.id, CARLA.id],
      });
      expect(wrapper.find('[data-pessoas-salvas]').text()).toContain('Salvo');
    });

    it('ninguém marcado: diz o que falta e não salva (tela 79)', async () => {
      const wrapper = await montar();
      await wrapper.find('[data-todas] input').setValue(true);
      await wrapper.find('[data-todas] input').setValue(false);
      // Só desmarcado na tela: o que vale continua salvo, então o topo não avisa; o aviso fica na lista.
      expect(wrapper.find('[data-falta-marcar]').exists()).toBe(false);
      expect(wrapper.find('[data-pessoas-do-canal] [data-resumo]').text()).toBe(
        'Ninguém marcado · ainda não salvo'
      );
      expect(wrapper.find('[data-ninguem-motivo]').text()).toBe(
        'Marque pelo menos uma pessoa para salvar.'
      );
      // A linha fica presa aberta: a seta, que não faria nada, não aparece.
      const linha = wrapper.find('[data-pessoas-do-canal] [data-abrir-linha]');
      expect(linha.attributes('aria-disabled')).toBe('true');
      expect(linha.find('.i-lucide-chevron-down').exists()).toBe(false);
      await wrapper.find('[data-salvar-pessoas]').trigger('click');
      expect(InboxMembersAPI.update).not.toHaveBeenCalled();
    });

    it('mexeu na lista: "Voltar como estava" desfaz sem marcar uma por uma', async () => {
      const wrapper = await montar();
      expect(wrapper.find('[data-voltar-como-estava]').exists()).toBe(false);
      await wrapper.find('[data-todas] input').setValue(true);
      await wrapper.find('[data-todas] input').setValue(false);
      await wrapper.find('[data-voltar-como-estava]').trigger('click');
      expect(caixa(wrapper, EU.id).element.checked).toBe(true);
      expect(caixa(wrapper, BRUNO.id).element.checked).toBe(true);
      expect(caixa(wrapper, CARLA.id).element.checked).toBe(false);
      expect(wrapper.find('[data-voltar-como-estava]').exists()).toBe(false);
      expect(wrapper.find('[data-salvar-pessoas]').exists()).toBe(false);
      expect(InboxMembersAPI.update).not.toHaveBeenCalled();
    });

    it('salvando: "Voltar como estava" sai até a resposta chegar', async () => {
      let responder;
      InboxMembersAPI.update.mockReturnValueOnce(
        new Promise(ok => {
          responder = ok;
        })
      );
      const wrapper = await montar();
      await caixa(wrapper, CARLA.id).setValue(true);
      expect(wrapper.find('[data-voltar-como-estava]').exists()).toBe(true);
      await wrapper.find('[data-salvar-pessoas]').trigger('click');
      expect(wrapper.find('[data-voltar-como-estava]').exists()).toBe(false);
      responder({});
      await flushPromises();
      expect(caixa(wrapper, CARLA.id).element.checked).toBe(true);
      expect(wrapper.find('[data-voltar-como-estava]').exists()).toBe(false);
    });

    it('ninguém salvo no canal: o topo avisa e leva à lista', async () => {
      InboxMembersAPI.show.mockResolvedValue({ data: { payload: [] } });
      const wrapper = await montar();
      // Com agente de IA: o aviso diz o que acontece quando ele passar a conversa.
      expect(wrapper.find('[data-falta-marcar] [data-ninguem]').text()).toBe(
        'Quando Bia passar a conversa, ninguém da equipe vai receber.'
      );
      expect(wrapper.find('[data-marcar-pessoas]').exists()).toBe(true);
      // Marcou alguém e salvou: o aviso sai.
      await caixa(wrapper, BRUNO.id).setValue(true);
      await wrapper.find('[data-salvar-pessoas]').trigger('click');
      await flushPromises();
      expect(wrapper.find('[data-falta-marcar]').exists()).toBe(false);
    });

    it('não salvou: o aviso fica no cartão e as marcações continuam (tela 80)', async () => {
      InboxMembersAPI.update.mockRejectedValueOnce(new Error('rede'));
      const wrapper = await montar();
      await caixa(wrapper, CARLA.id).setValue(true);
      await wrapper.find('[data-salvar-pessoas]').trigger('click');
      await flushPromises();
      const cartao = wrapper.find('[data-pessoas-do-canal]');
      expect(cartao.find('[data-nao-salvou]').exists()).toBe(true);
      expect(caixa(wrapper, CARLA.id).element.checked).toBe(true);
      await cartao.find('[data-tentar-de-novo]').trigger('click');
      await flushPromises();
      expect(InboxMembersAPI.update).toHaveBeenCalledTimes(2);
      expect(cartao.find('[data-nao-salvou]').exists()).toBe(false);
    });

    it('a equipe não veio: tenta de novo e pede ajuda com o motivo certo', async () => {
      estado.equipeChega = false;
      const wrapper = await montar();
      const cartao = wrapper.find('[data-pessoas-do-canal]');
      expect(cartao.find('[data-nao-carregou]').exists()).toBe(true);
      expect(cartao.find('[data-pedir-ajuda]').exists()).toBe(true);
      estado.equipeChega = true;
      await cartao.find('[data-carregar-agora]').trigger('click');
      await flushPromises();
      expect(cartao.find('[data-pessoas]').exists()).toBe(true);
    });

    describe('sair com a lista mudada e não salva (#3766)', () => {
      const PARTE = { path: '/app/accounts/7/settings/inboxes/42/quem-atende' };
      const OUTRA = { path: '/app/accounts/7/settings/inboxes/42/horario' };
      const abrirAviso = vi.fn();
      const fecharAviso = vi.fn();
      const montarComAviso = () => montar(CANAL, { attachTo: document.body });
      const aviso = () => document.querySelector('dialog');
      const tocar = async seletor => {
        aviso().querySelector(seletor).click();
        await flushPromises();
      };
      beforeEach(() => {
        HTMLDialogElement.prototype.showModal = abrirAviso;
        HTMLDialogElement.prototype.close = fecharAviso;
        // O jsdom não rola a tela: o teste confere o foco, não a rolagem.
        Element.prototype.scrollIntoView = vi.fn();
        abrirAviso.mockClear();
        fecharAviso.mockClear();
      });

      it('sem mudança, sai sem aviso', async () => {
        await montarComAviso();
        expect(guardas.sair(OUTRA, PARTE)).toBe(true);
        expect(guardas.trocar(OUTRA, PARTE)).toBe(true);
        expect(abrirAviso).not.toHaveBeenCalled();
      });

      it('com mudança: o aviso abre, diz quem continua valendo, e Salvar e sair grava e deixa sair', async () => {
        const wrapper = await montarComAviso();
        await caixa(wrapper, CARLA.id).setValue(true);
        const saida = guardas.trocar(OUTRA, PARTE);
        expect(abrirAviso).toHaveBeenCalledTimes(1);
        expect(aviso().querySelector('h3').textContent).toContain(
          'Você mudou quem atende neste canal e não salvou.'
        );
        expect(aviso().textContent).toContain(
          'Se sair agora, continua valendo o que estava salvo: Ana Souza e Bruno Lima.'
        );
        await tocar('[data-salvar-e-sair]');
        expect(InboxMembersAPI.update).toHaveBeenCalledWith({
          inboxId: 42,
          agentList: [EU.id, BRUNO.id, CARLA.id],
        });
        await expect(saida).resolves.toBe(true);
      });

      it('Sair sem salvar sai e não grava; Continuar aqui fica com as marcações', async () => {
        const wrapper = await montarComAviso();
        await caixa(wrapper, CARLA.id).setValue(true);
        let saida = guardas.sair(OUTRA, PARTE);
        await tocar('[data-continuar-aqui]');
        await expect(saida).resolves.toBe(false);
        expect(caixa(wrapper, CARLA.id).element.checked).toBe(true);
        saida = guardas.sair(OUTRA, PARTE);
        await tocar('[data-sair-sem-salvar]');
        await expect(saida).resolves.toBe(true);
        expect(InboxMembersAPI.update).not.toHaveBeenCalled();
      });

      it('fechar o aviso (Esc, tocar fora) é ficar', async () => {
        const wrapper = await montarComAviso();
        await caixa(wrapper, CARLA.id).setValue(true);
        const saida = guardas.sair(OUTRA, PARTE);
        // Esc no <dialog> dispara "cancel".
        aviso().dispatchEvent(new Event('cancel', { cancelable: true }));
        await expect(saida).resolves.toBe(false);
        expect(caixa(wrapper, CARLA.id).element.checked).toBe(true);
      });

      it('mexeu enquanto salvava: Salvar e sair grava também o que está na tela', async () => {
        let responder;
        InboxMembersAPI.update.mockReturnValueOnce(
          new Promise(ok => {
            responder = ok;
          })
        );
        const wrapper = await montarComAviso();
        await caixa(wrapper, CARLA.id).setValue(true);
        await wrapper.find('[data-salvar-pessoas]').trigger('click');
        await caixa(wrapper, BRUNO.id).setValue(false);
        const saida = guardas.sair(OUTRA, PARTE);
        await tocar('[data-salvar-e-sair]');
        // O servidor guardou o primeiro salvamento: a lista de agora já tem a Carla.
        InboxMembersAPI.show.mockResolvedValue({
          data: { payload: [EU, BRUNO, CARLA].map(({ id }) => ({ id })) },
        });
        responder({});
        await expect(saida).resolves.toBe(true);
        expect(InboxMembersAPI.update).toHaveBeenLastCalledWith({
          inboxId: 42,
          agentList: [EU.id, CARLA.id],
        });
      });

      it('não salvou ao sair: fica na parte, com o erro e o Tentar de novo em foco', async () => {
        InboxMembersAPI.update.mockRejectedValueOnce(new Error('rede'));
        const wrapper = await montarComAviso();
        await caixa(wrapper, CARLA.id).setValue(true);
        const saida = guardas.sair(OUTRA, PARTE);
        await tocar('[data-salvar-e-sair]');
        await expect(saida).resolves.toBe(false);
        const erro = wrapper.find('[data-pessoas-do-canal] [data-nao-salvou]');
        // O que continua valendo de verdade, além de que as marcações seguem na tela.
        expect(erro.text()).toContain(
          'Continua valendo o que estava salvo: Ana Souza e Bruno Lima.'
        );
        expect(document.activeElement).toBe(
          erro.find('[data-tentar-de-novo]').element
        );
        expect(caixa(wrapper, CARLA.id).element.checked).toBe(true);
      });

      it('salvamento já a caminho: Salvar e sair espera por ele, sem gravar duas vezes', async () => {
        let responder;
        InboxMembersAPI.update.mockReturnValueOnce(
          new Promise(ok => {
            responder = ok;
          })
        );
        const wrapper = await montarComAviso();
        await caixa(wrapper, CARLA.id).setValue(true);
        await wrapper.find('[data-salvar-pessoas]').trigger('click');
        const saida = guardas.sair(OUTRA, PARTE);
        await tocar('[data-salvar-e-sair]');
        responder({});
        await expect(saida).resolves.toBe(true);
        expect(InboxMembersAPI.update).toHaveBeenCalledTimes(1);
      });

      it('desistiu no meio (Sair sem salvar): o que mudou depois não é gravado', async () => {
        let responder;
        InboxMembersAPI.update.mockReturnValueOnce(
          new Promise(ok => {
            responder = ok;
          })
        );
        const wrapper = await montarComAviso();
        await caixa(wrapper, CARLA.id).setValue(true);
        await wrapper.find('[data-salvar-pessoas]').trigger('click');
        await caixa(wrapper, BRUNO.id).setValue(false);
        const saida = guardas.sair(OUTRA, PARTE);
        aviso().querySelector('[data-salvar-e-sair]').click();
        await tocar('[data-sair-sem-salvar]');
        await expect(saida).resolves.toBe(true);
        responder({});
        await flushPromises();
        expect(InboxMembersAPI.update).toHaveBeenCalledTimes(1);
      });

      it('ninguém marcado: o aviso leva de volta à lista para marcar alguém', async () => {
        const wrapper = await montarComAviso();
        await wrapper.find('[data-todas] input').setValue(true);
        await wrapper.find('[data-todas] input').setValue(false);
        const saida = guardas.sair(OUTRA, PARTE);
        await flushPromises();
        expect(aviso().textContent).toContain(
          'Você desmarcou todo mundo e não salvou.'
        );
        expect(aviso().textContent).toContain(
          'Para salvar, marque pelo menos uma pessoa. Se sair, continua valendo: Ana Souza e Bruno Lima.'
        );
        expect(aviso().querySelector('[data-salvar-e-sair]')).toBeNull();
        await tocar('[data-marcar-alguem]');
        await expect(saida).resolves.toBe(false);
        // O foco vai à primeira caixa da lista ("Todas as pessoas da equipe").
        expect(document.activeElement).toBe(
          wrapper.find('[data-todas] input').element
        );
        expect(InboxMembersAPI.update).not.toHaveBeenCalled();
      });

      it('só a consulta mudou: mesma parte, sem aviso', async () => {
        const wrapper = await montarComAviso();
        await caixa(wrapper, CARLA.id).setValue(true);
        expect(guardas.trocar({ ...PARTE, query: { a: 1 } }, PARTE)).toBe(true);
        expect(abrirAviso).not.toHaveBeenCalled();
      });

      it('fechar a aba: o navegador avisa só com algo por salvar', async () => {
        const wrapper = await montarComAviso();
        const fechar = () => {
          const evento = new Event('beforeunload', { cancelable: true });
          window.dispatchEvent(evento);
          return evento.defaultPrevented;
        };
        expect(fechar()).toBe(false);
        await caixa(wrapper, CARLA.id).setValue(true);
        expect(fechar()).toBe(true);
        montados.splice(montados.indexOf(wrapper), 1);
        wrapper.unmount();
        expect(fechar()).toBe(false);
      });

      it('quem só pode ver nunca vê o aviso', async () => {
        permissoes.clear();
        await montarComAviso();
        expect(aviso()).toBeNull();
        expect(guardas.sair(OUTRA, PARTE)).toBe(true);
      });
    });

    it('convidar só aparece para quem pode abrir a equipe', async () => {
      let wrapper = await montar();
      expect(wrapper.find('[data-convidar]').exists()).toBe(true);
      rotasAbertas.delete('agent_list');
      wrapper = await montar();
      expect(wrapper.find('[data-convidar]').exists()).toBe(false);
    });
  });

  describe('Como as conversas são divididas', () => {
    it('fechada, a linha resume: ligado ou desligado, e o limite', async () => {
      const wrapper = await montar({
        ...CANAL,
        enable_auto_assignment: true,
        auto_assignment_config: { max_assignment_limit: 5 },
      });
      expect(wrapper.find('[data-divisao] [data-resumo]').text()).toBe(
        'Ligado · até 5 conversas por pessoa'
      );
    });

    it('a chave salva na hora e Desfazer volta', async () => {
      const wrapper = await montar();
      const chave = wrapper.find('[data-dividir-sozinho]');
      expect(chave.attributes('aria-checked')).toBe('true');
      await chave.trigger('click');
      await esperarPausa();
      expect(atualizar).toHaveBeenCalledWith(expect.anything(), {
        id: 42,
        formData: false,
        enable_auto_assignment: false,
        auto_assignment_config: { max_assignment_limit: 8 },
      });
      await wrapper.find('[data-divisao] [data-desfazer]').trigger('click');
      await flushPromises();
      expect(atualizar).toHaveBeenLastCalledWith(
        expect.anything(),
        expect.objectContaining({ enable_auto_assignment: true })
      );
    });

    it('o máximo por pessoa muda com − e +, grava uma vez só e chega a Sem limite', async () => {
      const wrapper = await montar({
        ...CANAL,
        auto_assignment_config: { max_assignment_limit: 2 },
      });
      // Sem a atribuição nova, a tela de Atribuição não existe: nada aponta para ela.
      expect(wrapper.find('[data-onde-fica]').exists()).toBe(false);
      await wrapper.find('[data-menos]').trigger('click');
      await wrapper.find('[data-menos]').trigger('click');
      expect(wrapper.find('[data-valor]').text()).toBe('Sem limite');
      await esperarPausa();
      expect(atualizar).toHaveBeenCalledTimes(1);
      expect(atualizar).toHaveBeenCalledWith(
        expect.anything(),
        expect.objectContaining({
          auto_assignment_config: { max_assignment_limit: null },
        })
      );
    });

    it('mudar o máximo e a chave quase juntos não faz um pedido desfazer o outro', async () => {
      let responder;
      atualizar.mockImplementationOnce(
        () =>
          new Promise(resolve => {
            responder = resolve;
          })
      );
      const wrapper = await montar();
      await wrapper.find('[data-mais]').trigger('click');
      await esperarPausa();
      await wrapper.find('[data-dividir-sozinho]').trigger('click');
      await esperarPausa();
      // O primeiro (máximo 9) ainda não respondeu: a chave espera a vez.
      expect(atualizar).toHaveBeenCalledTimes(1);
      responder();
      await flushPromises();
      expect(atualizar).toHaveBeenCalledTimes(2);
      expect(atualizar).toHaveBeenLastCalledWith(
        expect.anything(),
        expect.objectContaining({
          enable_auto_assignment: false,
          auto_assignment_config: { max_assignment_limit: 9 },
        })
      );
    });

    it('a resposta de um pedido antigo não volta o contador para trás', async () => {
      const respostas = [];
      atualizar.mockImplementation(
        () =>
          new Promise(resolve => {
            respostas.push(resolve);
          })
      );
      const responder = () => respostas.shift()();
      const wrapper = await montar();
      await wrapper.find('[data-mais]').trigger('click');
      await esperarPausa();
      await wrapper.find('[data-mais]').trigger('click');
      await esperarPausa();
      responder();
      await flushPromises();
      // O 9 respondeu e o 10 ainda está no ar: a tela continua no 10.
      expect(wrapper.find('[data-valor]').text()).toBe('10');
      responder();
      await flushPromises();
      expect(wrapper.find('[data-valor]').text()).toBe('10');
      expect(atualizar).toHaveBeenLastCalledWith(
        expect.anything(),
        expect.objectContaining({
          auto_assignment_config: { max_assignment_limit: 10 },
        })
      );
    });

    it('com a atribuição v2, mostra a regra em uso e leva à Atribuição, sem o contador', async () => {
      estado.flags = ['agent_bots', 'assignment_v2', 'advanced_assignment'];
      assignmentPoliciesAPI.getInboxPolicy.mockResolvedValue({
        data: {
          name: 'Equipe de vendas',
          conversation_priority: 'longest_waiting',
          assignment_order: 'balanced',
        },
      });
      const wrapper = await montar();
      expect(wrapper.find('[data-maximo]').exists()).toBe(false);
      expect(wrapper.find('[data-regra]').text()).toContain(
        'Regra em uso: Equipe de vendas'
      );
      expect(wrapper.find('[data-abrir-atribuicao]').exists()).toBe(true);
    });
  });

  describe('quem só pode ver', () => {
    it('vê tudo travado, sem salvar, sem Desfazer e sem convidar', async () => {
      permissoes.clear();
      const wrapper = await montar();
      expect(opcao(wrapper, 'plataforma:9').element.disabled).toBe(true);
      expect(caixa(wrapper, EU.id).element.disabled).toBe(true);
      expect(wrapper.find('[data-salvar-pessoas]').exists()).toBe(false);
      expect(wrapper.find('[data-convidar]').exists()).toBe(false);
      expect(
        wrapper.find('[data-dividir-sozinho]').attributes('aria-disabled')
      ).toBe('true');
      expect(wrapper.find('[data-menos]').element.disabled).toBe(true);
      expect(wrapper.find('[data-salvo-desfazer]').exists()).toBe(false);
      expect(wrapper.find('[data-so-quem-cuida]').exists()).toBe(false);
    });
  });
});
