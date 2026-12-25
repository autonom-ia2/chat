import { mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import EtapaSozinho from '../components/EtapaSozinho.vue';
import { chaveDoModo, iaDeAssuntoLigada } from '../helpers/iaDeAssunto';
import en from 'dashboard/i18n/locale/en/crm.json';
import pt_BR from 'dashboard/i18n/locale/pt_BR/crm.json';

// #1676 — com a flag crm_avaliar_toda_mensagem da conta, a caixa de 1 funil tem
// a IA de assunto: "à mão" vira "quando entender o assunto" (texto próprio de
// 1 funil: um card para cada pedido) e "assim que chega" diz que a IA dá o
// nome. Sem a flag, os textos de sempre. A caixa de vários funis não muda.
const conta = vi.hoisted(() => ({ ia: false }));
vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  const getters = {
    'accounts/getAccount': () => () => ({
      features: { crm_avaliar_toda_mensagem: conta.ia },
    }),
    getCurrentAccountId: () => 1,
  };
  return { useMapGetter: nome => computed(() => getters[nome]()) };
});

const render = (props = {}) =>
  mount(EtapaSozinho, {
    props: {
      umFunil: true,
      modo: 'chegou',
      funil: 'Vendas',
      etapa: 'Novo',
      pessoa: 'Ana',
      ...props,
    },
    global: {
      plugins: [
        createI18n({
          legacy: false,
          locale: 'pt_BR',
          fallbackLocale: false,
          messages: { en, pt_BR },
        }),
      ],
    },
  });

const opcao = (wrapper, modo) => wrapper.find(`[data-modo="${modo}"]`).text();

describe('EtapaSozinho', () => {
  beforeEach(() => {
    conta.ia = false;
  });

  it('without the flag keeps the single-pipeline texts as before', () => {
    const wrapper = render();

    expect(opcao(wrapper, 'chegou')).toContain(
      'Toda conversa nova vira um card, sem esperar.'
    );
    expect(opcao(wrapper, 'off')).toContain('Não fazer nada sozinho');
    expect(opcao(wrapper, 'off')).toContain('A equipe cria cada card à mão.');
  });

  it('with the flag: "by hand" becomes "when it understands", with the one-pipeline text (a card per request)', () => {
    conta.ia = true;
    const wrapper = render({ modo: 'off' });

    expect(opcao(wrapper, 'off')).toContain(
      'Criar o card quando entender o assunto'
    );
    expect(opcao(wrapper, 'off')).toContain(
      'O sistema lê a conversa e cria um card para cada pedido do cliente.'
    );
    expect(opcao(wrapper, 'off')).not.toContain('à mão');
    expect(opcao(wrapper, 'off')).not.toContain('escolhe o funil certo');
    expect(wrapper.find('[data-exemplo] .i-lucide-hand').exists()).toBe(false);
    expect(wrapper.find('[data-exemplo]').text()).toContain(
      'O cliente pede dois produtos diferentes: são dois cards em Vendas.'
    );
    expect(wrapper.find('[data-exemplo]').text()).toContain(
      'Quero saber o preço do plano básico e também do plano completo.'
    );
    expect(wrapper.find('[data-exemplo]').text()).not.toContain('Quanto custa');
  });

  it('with the flag: "as soon as it arrives" says the AI names the card', () => {
    conta.ia = true;
    const wrapper = render();

    expect(opcao(wrapper, 'chegou')).toContain(
      'O card nasce com a primeira mensagem, e a IA dá o nome.'
    );
    expect(wrapper.find('[data-exemplo]').text()).toContain(
      'e a IA dá o nome quando entende o pedido'
    );
    expect(wrapper.find('[data-exemplo]').text()).toContain(
      'Oi! Quanto custa?'
    );
  });

  it('with the flag, "when it understands" in one pipeline shows the unclear-subject note and the pipeline AI warning', () => {
    conta.ia = true;
    const wrapper = render({ modo: 'off', funisSemIa: ['Vendas'] });

    expect(wrapper.find('[data-exemplo]').text()).toContain(
      'Se não der para entender o assunto'
    );
    expect(wrapper.find('[data-sem-ia]').exists()).toBe(true);
  });

  it('with the flag, "as soon as it arrives" also warns when the pipeline AI is off', () => {
    conta.ia = true;
    const wrapper = render({ funisSemIa: ['Vendas'] });

    expect(wrapper.find('[data-sem-ia]').exists()).toBe(true);
  });

  it('without the flag, one pipeline never shows the pipeline AI warning', () => {
    const wrapper = render({ modo: 'off', funisSemIa: ['Vendas'] });

    expect(wrapper.find('[data-sem-ia]').exists()).toBe(false);
  });

  it('with several pipelines the options stay the same, flag or not', () => {
    conta.ia = true;
    const wrapper = render({ umFunil: false, modo: 'off' });

    expect(opcao(wrapper, 'off')).toContain('Não fazer nada sozinho');
    expect(wrapper.find('[data-modo="suggest"]').exists()).toBe(true);
    expect(opcao(wrapper, 'auto')).toContain(
      'O sistema lê a conversa, escolhe o funil certo e cria o card.'
    );
  });
});

describe('chaveDoModo', () => {
  it.each([
    ['off', true, true, 'AUTO_UM'],
    ['chegou', true, true, 'CHEGOU_IA'],
    ['off', true, false, 'OFF'],
    ['chegou', true, false, 'CHEGOU'],
    ['off', false, true, 'OFF'],
    ['auto', false, true, 'AUTO'],
    ['suggest', false, false, 'SUGGEST'],
  ])('%s, one pipeline %s, flag %s -> %s', (modo, umFunil, ia, chave) => {
    expect(chaveDoModo(modo, umFunil, ia)).toBe(chave);
  });

  it('reads the flag from the account features', () => {
    expect(
      iaDeAssuntoLigada({ features: { crm_avaliar_toda_mensagem: true } })
    ).toBe(true);
    expect(iaDeAssuntoLigada({ features: {} })).toBe(false);
    expect(iaDeAssuntoLigada(null)).toBe(false);
  });

  it('with an agent that does not call the team, the example promises nobody (#4255)', () => {
    conta.ia = false;
    const wrapper = render({ agente: 'Issy' });

    expect(wrapper.find('[data-exemplo]').text()).toContain(
      'O card nasce em Vendas, na etapa Novo. A conversa fica com Issy.'
    );
    expect(wrapper.find('[data-exemplo]').text()).not.toContain('Ana');
  });

  it('when the subject is not clear, says who keeps the conversation (#4255)', () => {
    const wrapper = render({
      umFunil: false,
      modo: 'auto',
      agenteSemCard: 'Issy',
    });

    expect(wrapper.find('[data-exemplo]').text()).toContain(
      'a conversa fica com Issy, sem card.'
    );
  });
});
