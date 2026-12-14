import { mount } from '@vue/test-utils';
import LivreCondicao from '../components/LivreCondicao.vue';
import LivreAvisoDeHorario from '../components/LivreAvisoDeHorario.vue';

// #3471 — o id do contato (número) escrito como nome nunca casa: a automação
// ficava ligada sem rodar. O campo só leva número para o servidor e, com texto,
// diz o que corrigir.
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: chave => chave }) }));
const mockPode = vi.hoisted(() => ({ valor: true }));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ checkPermissions: () => mockPode.valor }),
}));

const OPERADORES = [
  { op: 'igual', pede_valor: true, frase: 'IGUAL' },
  { op: 'vazio', pede_valor: false, frase: 'VAZIO' },
];
const CATALOGO = {
  operadores: OPERADORES,
  valores: [
    { caminho: 'contato.id', frase: 'CONTATO_ID', numerico: true },
    { caminho: 'card.etapa_id', frase: 'CARD_ETAPA_ID', numerico: true },
    { caminho: 'conversa.status', frase: 'STATUS' },
  ],
  passos: [],
};
const condicao = (campo, valor) => ({
  campo: { $valor: campo },
  op: 'igual',
  valor,
});

const montar = modelValue =>
  mount(LivreCondicao, {
    props: { modelValue, catalogo: CATALOGO, atributosDo: () => [] },
    global: {
      mocks: { $t: chave => chave },
      stubs: { ChoiceSelect: true, Input: true },
    },
  });
const campoDeValor = wrapper => wrapper.findComponent('[data-valor-condicao]');

describe('número na condição', () => {
  it('texto no id do contato mostra o que corrigir e aponta a etiqueta', () => {
    const campo = campoDeValor(montar(condicao('contato.id', 'campanha')));

    expect(campo.attributes('message')).toBe(
      'AUTOMACAO_LIVRE.ALTERAR_PAINEL.VALOR_NUMERO_DO_CONTATO'
    );
    expect(campo.props('messageType')).toBe('error');
  });

  it('texto em outro número usa a frase geral', () => {
    const campo = campoDeValor(montar(condicao('card.etapa_id', 'Novo')));

    expect(campo.attributes('message')).toBe(
      'AUTOMACAO_LIVRE.ALTERAR_PAINEL.VALOR_NUMERO'
    );
  });

  it('número e campo de texto não mostram aviso', () => {
    const numero = campoDeValor(montar(condicao('contato.id', 42)));
    const texto = campoDeValor(montar(condicao('conversa.status', 'open')));

    expect(numero.attributes('message')).toBe('');
    expect(texto.attributes('message')).toBe('');
  });

  it('o número digitado vai como número; o texto vai como está', () => {
    const wrapper = montar(condicao('contato.id', ''));
    const campo = campoDeValor(wrapper);

    campo.vm.$emit('update:modelValue', '12');
    campo.vm.$emit('update:modelValue', 'abc');

    expect(wrapper.emitted('update:modelValue')).toEqual([
      [condicao('contato.id', 12)],
      [condicao('contato.id', 'abc')],
    ]);
  });
});

describe('LivreAvisoDeHorario', () => {
  const montarAviso = pode => {
    mockPode.valor = pode;
    return mount(LivreAvisoDeHorario, {
      props: { caixas: [{ id: 7, nome: 'Vendas' }] },
      global: {
        mocks: { $t: (chave, valores) => `${chave}${valores?.nome ?? ''}` },
        stubs: { RouterLink: { props: ['to'], template: '<a><slot /></a>' } },
      },
    });
  };

  it('quem pode abrir a caixa recebe o link para o horário dela', () => {
    const link = montarAviso(true).findComponent('[data-definir-horario]');

    expect(link.props('to')).toEqual({
      name: 'settings_inbox_show',
      params: { inboxId: 7, tab: 'business-hours' },
    });
    expect(link.text()).toBe('AUTOMACAO_LIVRE.SEM_HORARIO.DEFINIRVendas');
  });

  it('quem não pode abrir vê quem pede, sem link', () => {
    const wrapper = montarAviso(false);

    expect(wrapper.find('[data-definir-horario]').exists()).toBe(false);
    expect(wrapper.find('[data-pedir-horario]').text()).toBe(
      'AUTOMACAO_LIVRE.SEM_HORARIO.PEDIRVendas'
    );
  });
});
