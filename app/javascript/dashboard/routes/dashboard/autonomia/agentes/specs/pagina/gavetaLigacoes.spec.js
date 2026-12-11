import { ref } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import GavetaLigacoes from '../../components/pagina/GavetaLigacoes.vue';

// #3530 — a gaveta das ligações sem a chave "atende: Sim/Não": as escolhas de horário dizem tudo. "Não atende" no
// horário e fora dele grava `inbound: false`; a regra gravada com `inbound: false` abre com "Não atende" marcado.
const gravar = vi.fn(async () => ({}));
vi.mock('vue-router', () => ({
  useRouter: () => ({ resolve: () => ({ href: '/app/quem-recebe' }) }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ currentAccount: ref({ name: 'Vendas Centro' }) }),
}));
vi.mock('../../composables/usePermissoesDaJornada', () => ({
  usePermissoesDaJornada: () => ({
    podeColocarChave: ref(true),
    podeEscolherQuemRecebe: ref(true),
  }),
}));
vi.mock('../../composables/useLigacoesDoAgente', async importOriginal => ({
  ...(await importOriginal()),
  useCaminhosDasLigacoes: () => ({ colocarChave: vi.fn() }),
  useSalvarLigacoes: () => ({ salvando: ref(false), salvar: gravar }),
}));

const LIGACOES = {
  chave_propria: true,
  canal: { nome: 'WhatsApp Vendas Centro', com_horario: true },
};

const montar = regra =>
  mount(GavetaLigacoes, {
    props: { agente: { id: 7 }, nome: 'Bia', ligacoes: { ...LIGACOES, regra } },
    global: {
      stubs: {
        AgenteGaveta: {
          template: '<div><slot /><slot name="rodape" /></div>',
        },
        AgenteBotao: {
          emits: ['click'],
          template:
            '<button v-bind="$attrs" @click="$emit(\'click\')"><slot /></button>',
        },
      },
    },
  });

const marcada = (wrapper, grupo) =>
  wrapper
    .findAll('[role="radiogroup"]')
    [grupo].find('[aria-checked="true"]')
    .text();

describe('GavetaLigacoes (#3530)', () => {
  beforeEach(() => gravar.mockClear());

  it('não tem a chave "atende: Sim/Não"; voz, saudação e privacidade estão sempre à vista', () => {
    const wrapper = montar(null);
    expect(wrapper.find('[role="switch"]').exists()).toBe(false);
    expect(wrapper.find('[data-saudacao]').exists()).toBe(true);
    expect(wrapper.find('[data-voz]').exists()).toBe(true);
  });

  it('"Não atende" no horário e fora dele grava inbound: false', async () => {
    const wrapper = montar({
      inbound: true,
      answer: { business_hours: 'now', outside: 'now', rings: 4 },
    });
    const grupos = wrapper.findAll('[role="radiogroup"]');
    await grupos[0].findAll('[role="radio"]')[0].trigger('click');
    await grupos[1].findAll('[role="radio"]')[0].trigger('click');
    await wrapper.get('[data-salvar]').trigger('click');
    await flushPromises();

    expect(gravar).toHaveBeenCalledWith(
      { id: 7 },
      expect.objectContaining({
        inbound: false,
        answer: expect.objectContaining({
          business_hours: 'never',
          outside: 'never',
        }),
      })
    );
  });

  it('a regra antiga com inbound: false abre com "Não atende" marcado nos dois', () => {
    const wrapper = montar({
      inbound: false,
      answer: { business_hours: 'after_rings', outside: 'now', rings: 4 },
    });
    const nunca = 'AGENTS.JORNADA.PAGINA.LIGACOES.GAVETA.NEVER_TITULO';
    expect(marcada(wrapper, 0)).toContain(nunca);
    expect(marcada(wrapper, 1)).toContain(nunca);
  });
});

// #3622 — a voz escolhida pela pessoa não "combina com o nome": a frase diz que foi ela.
// O i18n vazio dos testes não desenha os slots do I18nT: este mostra a chave e o link.
const I18N_T = {
  props: ['keypath'],
  template: '<p v-bind="$attrs">{{ keypath }}<slot name="acao" /></p>',
};

describe('GavetaLigacoes e a origem da voz (#3622)', () => {
  const montarComVoz = (origem, extra = { podeMudar: true }) =>
    mount(GavetaLigacoes, {
      props: {
        agente: { id: 7, voz: { genero: 'feminina', origem, aviso: null } },
        nome: 'Victor',
        ligacoes: { ...LIGACOES, voz: 'feminina', regra: null },
        ...extra,
      },
      global: {
        stubs: {
          AgenteGaveta: {
            template: '<div><slot /><slot name="rodape" /></div>',
          },
          I18nT: I18N_T,
        },
      },
    });
  const GAVETA = 'AGENTS.JORNADA.PAGINA.LIGACOES.GAVETA';

  it('voz que veio do nome: diz que combina com o nome', () => {
    const texto = montarComVoz('nome').get('[data-voz]').text();
    expect(texto).toContain(`${GAVETA}.VOZ_TEXTO`);
    expect(texto).not.toContain('VOZ_TEXTO_ESCOLHIDA');
  });

  it('voz escolhida pela pessoa: diz que foi ela', () => {
    expect(montarComVoz('pessoa').get('[data-voz]').text()).toContain(
      `${GAVETA}.VOZ_TEXTO_ESCOLHIDA`
    );
  });

  it('"Mudar conversando" na frase da voz é link quando a pessoa pode usá-lo', async () => {
    const wrapper = montarComVoz('nome', { podeMudar: true });
    await wrapper.get('[data-voz] [data-ir-mudar]').trigger('click');
    expect(wrapper.emitted('mudar')).toHaveLength(1);

    const semMudar = montarComVoz('nome', { podeMudar: false });
    expect(semMudar.find('[data-voz] [data-ir-mudar]').exists()).toBe(false);
    expect(semMudar.get('[data-voz]').text()).toContain(
      `${GAVETA}.VOZ_TEXTO_SEM_ACAO`
    );
  });
});

// #3606 C1 — "Depois da ligação, mandar no WhatsApp o que ficou combinado" (`escreve_depois`): opção do dono,
// desligada por padrão, só à vista quando o agente atende alguma ligação.
describe('GavetaLigacoes e o combinado por escrito (#3606)', () => {
  beforeEach(() => gravar.mockClear());

  const caixa = wrapper =>
    wrapper.get('[data-escreve-depois] [role="checkbox"]');
  const salvar = async wrapper => {
    await wrapper.get('[data-salvar]').trigger('click');
    await flushPromises();
  };

  it('da primeira vez vem desmarcada e grava escreve_depois: false', async () => {
    const wrapper = montar(null);
    expect(caixa(wrapper).attributes('aria-checked')).toBe('false');
    await salvar(wrapper);
    expect(gravar).toHaveBeenCalledWith(
      { id: 7 },
      expect.objectContaining({ escreve_depois: false })
    );
  });

  it('marcar grava escreve_depois: true', async () => {
    const wrapper = montar(null);
    await caixa(wrapper).trigger('click');
    expect(caixa(wrapper).attributes('aria-checked')).toBe('true');
    await salvar(wrapper);
    expect(gravar).toHaveBeenCalledWith(
      { id: 7 },
      expect.objectContaining({ escreve_depois: true })
    );
  });

  it('a regra gravada com a opção abre marcada, e desmarcar grava false', async () => {
    const wrapper = montar({
      inbound: true,
      answer: { business_hours: 'now', outside: 'now', rings: 4 },
      escreve_depois: true,
    });
    expect(caixa(wrapper).attributes('aria-checked')).toBe('true');
    await caixa(wrapper).trigger('click');
    await salvar(wrapper);
    expect(gravar).toHaveBeenCalledWith(
      { id: 7 },
      expect.objectContaining({ escreve_depois: false })
    );
  });

  it('a caixa é descrita pela dica (o que vale mesmo sem marcar)', () => {
    const wrapper = montar(null);
    const dica = caixa(wrapper).attributes('aria-describedby');
    expect(
      wrapper.get(`[data-escreve-depois] [id="${dica}"]`).text()
    ).toContain('DEPOIS_DICA');
  });

  it('com "Não atende" no horário e fora dele, a seção some', () => {
    const wrapper = montar({
      inbound: false,
      answer: { business_hours: 'never', outside: 'never', rings: 4 },
    });
    expect(wrapper.find('[data-escreve-depois]').exists()).toBe(false);
  });
});
