import { mount } from '@vue/test-utils';
import LivreCondicao from '../components/LivreCondicao.vue';
import LivreAvisoDeValor from '../components/LivreAvisoDeValor.vue';
import LivreAvisoSemAcesso from '../components/LivreAvisoSemAcesso.vue';
import { comAnuncios } from '../catalogo';
import { fraseDaCondicao, operadoresDoValor } from '../frases';

// #3474 — o último anúncio clicado se escolhe entre os anúncios que a conta já
// recebeu, nunca se escreve; o aviso diz o que escolher quando o valor salvo
// não existe.
vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (chave, valores) =>
      valores ? `${chave} ${JSON.stringify(valores)}` : chave,
  }),
}));

const OPERADORES = [
  { op: 'igual', pede_valor: true, frase: 'IGUAL' },
  { op: 'diferente', pede_valor: true, frase: 'DIFERENTE' },
  { op: 'contem', pede_valor: true, frase: 'CONTEM' },
  { op: 'nao_contem', pede_valor: true, frase: 'NAO_CONTEM' },
  { op: 'vazio', pede_valor: false, frase: 'VAZIO' },
  { op: 'preenchido', pede_valor: false, frase: 'PREENCHIDO' },
];
const DADOS = {
  operadores: OPERADORES,
  valores: [
    { caminho: 'card.anuncio', frase: 'ANUNCIO', permissao: 'meta_ads_view' },
    { caminho: 'contato.nome', frase: 'NOME' },
  ],
  passos: [],
  anuncios: ['Seguro auto sem complicação', 'Fale com a gente'],
};
const condicao = (campo, valor, op = 'igual') => ({
  campo: { $valor: campo },
  op,
  valor,
});

const montar = (modelValue, catalogo) =>
  mount(LivreCondicao, {
    props: { modelValue, catalogo, atributosDo: () => [] },
    global: {
      mocks: { $t: chave => chave },
      stubs: { ChoiceSelect: true, Input: true },
    },
  });

describe('comAnuncios', () => {
  it('põe os nomes da conta como opções e deixa "contém" para o pedaço', () => {
    const catalogo = comAnuncios(DADOS);
    const item = catalogo.valores.find(v => v.caminho === 'card.anuncio');

    expect(item.opcoes).toEqual([
      {
        valor: 'Seguro auto sem complicação',
        rotulo: 'Seguro auto sem complicação',
      },
      { valor: 'Fale com a gente', rotulo: 'Fale com a gente' },
    ]);
    expect(operadoresDoValor('card.anuncio', catalogo).map(o => o.op)).toEqual([
      'igual',
      'diferente',
      'contem',
      'nao_contem',
      'vazio',
      'preenchido',
    ]);
    expect(
      operadoresDoValor('card.anuncio', catalogo).find(o => o.op === 'igual')
        .pede_valor
    ).toBe(true);
  });

  it('não mexe nos outros valores', () => {
    const catalogo = comAnuncios(DADOS);

    expect(catalogo.valores.find(v => v.caminho === 'contato.nome')).toEqual(
      DADOS.valores[1]
    );
  });

  it('sem nomes, a lista vai vazia (e a tela diz por quê)', () => {
    const { anuncios, ...semNomes } = DADOS;
    const item = comAnuncios(semNomes).valores.find(
      v => v.caminho === 'card.anuncio'
    );

    expect(anuncios).toHaveLength(2);
    expect(item.opcoes).toEqual([]);
    expect(item.sem_opcoes).toBe('AUTOMACAO_LIVRE.ALTERAR_PAINEL.SEM_ANUNCIOS');
  });

  it('a frase da condição mostra o nome do anúncio', () => {
    const frase = fraseDaCondicao(
      condicao('card.anuncio', 'Fale com a gente'),
      comAnuncios(DADOS),
      (chave, valores) => `${chave}|${valores?.valor ?? ''}`
    );

    expect(frase).toContain('Fale com a gente');
  });
});

describe('LivreCondicao com o último anúncio clicado', () => {
  const campoDeValor = wrapper =>
    wrapper.findComponent('[data-valor-condicao]');

  it('escolhe entre os anúncios da conta, sem campo de texto', () => {
    const campo = campoDeValor(
      montar(condicao('card.anuncio', 'Fale com a gente'), comAnuncios(DADOS))
    );

    expect(campo.props('options').map(o => o.label)).toEqual([
      'Seguro auto sem complicação',
      'Fale com a gente',
    ]);
  });

  it('"contém" escreve o pedaço (auto), sem lista', () => {
    const wrapper = montar(
      condicao('card.anuncio', 'auto', 'contem'),
      comAnuncios(DADOS)
    );

    expect(
      wrapper.findComponent('[data-valor-condicao]').props('options')
    ).toBeUndefined();
    expect(wrapper.find('[data-sem-opcoes]').exists()).toBe(false);
  });

  it('o nome salvo que a conta não tem continua à vista para trocar', () => {
    const campo = campoDeValor(
      montar(condicao('card.anuncio', 'auto'), comAnuncios(DADOS))
    );

    expect(campo.props('options').at(-1)).toEqual({
      value: 'auto',
      label: 'auto',
      hint: 'AUTOMACAO_LIVRE.ALTERAR_PAINEL.ANUNCIO_SEM_CLIENTE',
    });
  });

  it('conta sem anúncio com nome diz quando a lista aparece, em vez de pedir texto', () => {
    const { anuncios, ...semNomes } = DADOS;
    const wrapper = montar(condicao('card.anuncio', ''), comAnuncios(semNomes));

    expect(anuncios).toHaveLength(2);
    expect(wrapper.find('[data-sem-opcoes]').text()).toBe(
      'AUTOMACAO_LIVRE.ALTERAR_PAINEL.SEM_ANUNCIOS'
    );
    expect(wrapper.find('[data-valor-condicao]').exists()).toBe(false);
  });

  it('campo de texto comum continua sendo digitado', () => {
    const wrapper = montar(
      condicao('contato.nome', 'Maria', 'contem'),
      comAnuncios(DADOS)
    );

    expect(
      wrapper.findComponent('[data-valor-condicao]').props('options')
    ).toBeUndefined();
    expect(wrapper.find('[data-sem-opcoes]').exists()).toBe(false);
  });
});

describe('LivreAvisoDeValor', () => {
  const P = 'AUTOMACAO_LIVRE.SEM_CORRESPONDENCIA';
  const montarAviso = avisos =>
    mount(LivreAvisoDeValor, {
      props: { avisos },
      global: { mocks: { $t: (chave, n) => `${chave}|${n}` } },
    });

  it('diz o anúncio que não existe e o que escolher, com quantos mais há', () => {
    const texto = montarAviso([
      {
        tipo: 'anuncio',
        valor: 'auto',
        opcoes: ['Fale com a gente', 'Seguro auto sem complicação'],
        total: 8,
      },
    ]).text();

    expect(texto).toContain(`${P}.TITULO|1`);
    expect(texto).toContain(`${P}.ANUNCIO {"valor":"auto"`);
    expect(texto).toContain('Fale com a gente, Seguro auto sem complicação');
    expect(texto).toContain(`${P}.MAIS`);
  });

  it('conta sem nada para escolher usa a frase própria, de anúncio e de etiqueta', () => {
    const texto = montarAviso([
      { tipo: 'anuncio', valor: 'auto', opcoes: [], total: 0 },
      { tipo: 'etiqueta_do_contato', valor: 'vip', opcoes: [], total: 0 },
    ]).text();

    expect(texto).toContain(`${P}.TITULO|2`);
    expect(texto).toContain(`${P}.ANUNCIO_NENHUM`);
    expect(texto).toContain(`${P}.ETIQUETA_NENHUMA`);
  });
});

describe('LivreAvisoSemAcesso', () => {
  const P = 'AUTOMACAO_LIVRE.SEM_ACESSO';

  it('diz o que quem ligou não vê e o único caminho: ligar de novo, com a permissão', () => {
    const texto = mount(LivreAvisoSemAcesso, {
      props: { tipos: ['anuncio_de_origem', 'valor_de_venda'] },
      global: { mocks: { $t: chave => chave } },
    }).text();

    expect(texto).toContain(`${P}.TITULO`);
    expect(texto).toContain(`${P}.ANUNCIO_DE_ORIGEM`);
    expect(texto).toContain(`${P}.VALOR_DE_VENDA`);
    expect(texto).toContain(`${P}.O_QUE_FAZER`);
  });
});
