import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import DadosDoSeguro from '../../components/carteira/DadosDoSeguro.vue';
import PagamentoDoSeguro from '../../components/carteira/PagamentoDoSeguro.vue';
import { carteiraFonte } from '../../fonte/carteiraFonte';
import { aoMeioDia, daCarteira } from './apoio';

// O pagamento que a apólice traz (#4146), na gaveta do seguro, com o texto de
// verdade em pt_BR: o que cada caso diz, a lista que abre no lugar e "Conferir
// no PDF". Todos os dados são inventados.
const { lerSeguro } = vi.hoisted(() => ({ lerSeguro: vi.fn() }));
vi.mock('dashboard/api/relacionamentosSeguros', () => ({
  default: { seguro: lerSeguro },
}));

withFullI18n('pt_BR');

const JA_PAGO = 'Aqui não aparece o que já foi pago.';
const parcela = (mes, valor = 250, ano = 2026) => ({
  vence: aoMeioDia(ano, mes, 10),
  valor,
});
const TRES = [parcela(10), parcela(11), parcela(12)];
const SEM_NADA = {
  quantidade: null,
  valorDeCada: null,
  forma: null,
  incompleta: false,
  parcelas: [],
  proxima: null,
  aVencer: null,
};

let montada;
const montar = (pagamento, resto = {}, props = {}) => {
  montada = mount(PagamentoDoSeguro, {
    attachTo: document.body,
    props: {
      seguro: {
        id: 7,
        canceladoEm: null,
        pagamento: { ...SEM_NADA, ...pagamento },
        ...resto,
      },
      ...props,
    },
  });
  return montada;
};
afterEach(() => {
  montada?.unmount();
  montada = null;
});

// O Intl separa "R$" do número com um espaço que não quebra.
const limpo = texto => texto.split('\u00a0').join(' ');
const texto = (w, nome) => {
  const peca = w.find(daCarteira(nome));
  return peca.exists() ? limpo(peca.text()) : null;
};
const linhas = w =>
  ['forte', 'segunda', 'forma', 'nota'].map(nome =>
    texto(w, `pagamento-${nome}`)
  );
const botao = w => texto(w, 'ver-parcelas');
const listadas = w =>
  w
    .findAll(`${daCarteira('lista-de-parcelas')} li`)
    .map(li => limpo(li.text()).split(' ').filter(Boolean).join(' '));

describe('o que o bloco diz', () => {
  const PROXIMA = {
    quantidade: 3,
    parcelas: TRES,
    forma: 'Boleto',
    proxima: { ...TRES[1], hoje: false },
    aVencer: { quantas: 2, valor: 500 },
  };

  it('a próxima parcela e o que ainda vai vencer vêm primeiro', () => {
    const w = montar(PROXIMA);
    expect(linhas(w)).toEqual([
      'Próxima: 10/11/2026, R$ 250,00',
      'A vencer: 2 de 3 parcelas, R$ 500,00',
      'Boleto',
      JA_PAGO,
    ]);
    expect(botao(w)).toBe('Ver as 3 parcelas');
    expect(w.find(daCarteira('conferir-no-pdf')).exists()).toBe(false);
  });

  it('diz quando a próxima é hoje', () => {
    const w = montar({ ...PROXIMA, proxima: { ...TRES[1], hoje: true } });
    expect(linhas(w)[0]).toBe('Próxima: hoje, R$ 250,00');
  });

  it('todas já passaram: diz quando venceu a última', () => {
    const w = montar({ quantidade: 3, parcelas: TRES });
    expect(linhas(w)).toEqual([
      'A última venceu em 10/12/2026',
      '3 parcelas de R$ 250,00',
      null,
      JA_PAGO,
    ]);
  });

  it('no seguro cancelado, não há próxima', () => {
    const cancelado = { canceladoEm: aoMeioDia(2026, 11, 1) };
    expect(
      linhas(montar({ quantidade: 3, parcelas: TRES }, cancelado))
    ).toEqual(['3 parcelas de R$ 250,00', null, null, JA_PAGO]);
    montada.unmount();
    const diferentes = [parcela(10, 312.4), parcela(11, 243.07)];
    const w = montar({ quantidade: 2, parcelas: diferentes }, cancelado);
    expect(linhas(w)[0]).toBe('2 parcelas, R$ 555,47 no total');
  });

  it.each([
    [
      { valorDeCada: 245.9 },
      '10 parcelas de R$ 245,90',
      `A apólice não diz as datas. ${JA_PAGO}`,
    ],
    [{}, '10 parcelas', `A apólice não diz as datas. ${JA_PAGO}`],
    [
      { incompleta: true },
      '10 parcelas',
      `Não consegui ler as datas. ${JA_PAGO}`,
    ],
  ])('sem as datas, diz quantas são e o que falta', (mais, forte, nota) => {
    const w = montar({ quantidade: 10, ...mais });
    expect(linhas(w)).toEqual([forte, null, null, nota]);
    expect(botao(w)).toBeNull();
    expect(w.find(daCarteira('conferir-no-pdf')).exists()).toBe(
      Boolean(mais.incompleta)
    );
  });

  it.each([
    [{ valorDeCada: 2500 }, 'À vista, R$ 2.500,00', null],
    [{}, 'À vista', null],
    [{ parcelas: [TRES[0]] }, 'À vista, R$ 250,00', 'Venceu em 10/10/2026'],
    [
      { parcelas: [TRES[0]], proxima: { ...TRES[0], hoje: false } },
      'À vista, R$ 250,00',
      'Vence em 10/10/2026',
    ],
    [
      { parcelas: [TRES[0]], proxima: { ...TRES[0], hoje: true } },
      'À vista, R$ 250,00',
      'Vence hoje',
    ],
  ])('à vista não tem lista', (mais, forte, segunda) => {
    const w = montar({ quantidade: 1, forma: 'Pix', ...mais });
    expect(linhas(w)).toEqual([forte, segunda, 'Pix', JA_PAGO]);
    expect(botao(w)).toBeNull();
  });

  it.each([
    [{}, 'À vista'],
    [{ valorDeCada: 2500 }, 'À vista, R$ 2.500,00'],
  ])('à vista sem a data lida: diz o que falta e abre o PDF', (mais, forte) => {
    const w = montar({ quantidade: 1, incompleta: true, ...mais });
    expect(linhas(w)).toEqual([
      forte,
      null,
      null,
      `Não consegui ler a data. ${JA_PAGO}`,
    ]);
    expect(botao(w)).toBeNull();
    expect(w.find(daCarteira('conferir-no-pdf')).exists()).toBe(true);
  });

  it('só a forma de pagamento', () => {
    expect(linhas(montar({ forma: 'Boleto' }))).toEqual([
      'Boleto',
      null,
      null,
      `A apólice não diz as parcelas. ${JA_PAGO}`,
    ]);
  });
});

describe('quando não deu para ler todas', () => {
  it.each([
    [3, 10, 'Li 3 das 10 parcelas', 'Não consegui ler as outras 7.', 3],
    [2, 3, 'Li 2 das 3 parcelas', 'Não consegui ler 1 delas.', 2],
    [3, 3, 'Li 3 parcelas no PDF', 'Pode faltar parcela.', 3],
    [2, 1, 'Li 2 parcelas no PDF', 'Pode faltar parcela.', 2],
    [3, null, 'Li 3 parcelas no PDF', 'Pode faltar parcela.', 3],
  ])('%i lidas de %s', (lidas, quantidade, forte, nota, quantas) => {
    const parcelas = TRES.slice(0, lidas);
    const w = montar({ quantidade, incompleta: true, parcelas });
    expect(linhas(w)).toEqual([forte, null, null, `${nota} ${JA_PAGO}`]);
    expect(botao(w)).toBe(`Ver as ${quantas} que li`);
  });

  it('uma só: os botões não contam', async () => {
    const w = montar({
      quantidade: 10,
      incompleta: true,
      parcelas: [TRES[0]],
    });
    expect(linhas(w)[0]).toBe('Li 1 das 10 parcelas');
    expect(botao(w)).toBe('Ver a que li');
    await w.get(daCarteira('ver-parcelas')).trigger('click');
    expect(botao(w)).toBe('Esconder');
  });

  it('"Conferir no PDF" pede o PDF, uma vez enquanto ele abre', async () => {
    const w = montar({ quantidade: 10, incompleta: true, parcelas: TRES });
    await w.get(daCarteira('conferir-no-pdf')).trigger('click');
    expect(w.emitted('verPdf')).toHaveLength(1);
    await w.setProps({ abrindoPdf: true });
    await w.get(daCarteira('conferir-no-pdf')).trigger('click');
    expect(w.emitted('verPdf')).toHaveLength(1);
  });
});

describe('a lista', () => {
  it('abre e fecha no lugar, com a próxima marcada', async () => {
    const w = montar({
      quantidade: 3,
      parcelas: TRES,
      proxima: { ...TRES[1], hoje: false },
      aVencer: { quantas: 2, valor: 500 },
    });
    const abrir = w.get(daCarteira('ver-parcelas'));
    expect(abrir.attributes('aria-expanded')).toBe('false');
    expect(listadas(w)).toEqual([]);

    await abrir.trigger('click');
    expect(botao(w)).toBe('Esconder as parcelas');
    expect(abrir.attributes('aria-expanded')).toBe('true');
    expect(w.get(daCarteira('lista-de-parcelas')).attributes('id')).toBe(
      abrir.attributes('aria-controls')
    );
    expect(listadas(w)).toEqual([
      '10/10/2026 R$ 250,00',
      '10/11/2026 PróximaR$ 250,00',
      '10/12/2026 R$ 250,00',
    ]);

    await abrir.trigger('click');
    expect(listadas(w)).toEqual([]);
  });
});

describe('o corretor, nos dados do seguro', () => {
  const dados = corretorNaApolice => {
    montada = mount(DadosDoSeguro, {
      props: {
        seguro: {
          tipo: 'auto',
          seguradora: 'Seguradora Exemplo',
          numero: 'EX-000111',
          comeca: null,
          termina: aoMeioDia(2027, 9, 10),
          valor: null,
          bem: 'Carro Exemplo 2022',
          origem: { tipo: 'planilha', em: aoMeioDia(2026, 9, 12) },
          corretorNaApolice,
        },
      },
    });
    const linha = montada.find('[data-dado="corretor"]');
    return linha.exists() ? linha.text() : null;
  };

  it.each([
    [{ nome: 'Corretora Exemplo', susep: '10.2030405' }, 'Corretora Exemplo'],
    [{ nome: null, susep: '10.2030405' }, 'SUSEP 10.2030405'],
  ])('só o nome, ou a SUSEP sem ele', (corretor, esperado) => {
    expect(dados(corretor)).toBe(`Corretor na apólice${esperado}`);
  });

  it('sem corretor na apólice, a linha não existe', () => {
    expect(dados(null)).toBeNull();
    montada.unmount();
    expect(dados(undefined)).toBeNull();
  });
});

it('a fonte traduz as datas das parcelas, e o seguro sem pagamento segue sem', async () => {
  const uma = { vence: '2026-11-10', valor: 250 };
  lerSeguro.mockResolvedValueOnce({
    data: {
      id: 7,
      pagamento: {
        ...SEM_NADA,
        parcelas: [uma],
        proxima: { ...uma, hoje: true },
      },
    },
  });
  const { pagamento } = await carteiraFonte({ demo: null }).seguro(7);
  expect(pagamento.parcelas).toEqual([parcela(11)]);
  expect(pagamento.proxima).toEqual({ ...parcela(11), hoje: true });

  lerSeguro.mockResolvedValueOnce({ data: { id: 7, pagamento: null } });
  expect((await carteiraFonte({ demo: null }).seguro(7)).pagamento).toBeNull();
});
