import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import en from 'dashboard/i18n/locale/en/relacionamentosOportunidades.json';
import OportunidadesDaCarteira from '../../components/carteira/OportunidadesDaCarteira.vue';
import SecaoSeguros from '../../components/carteira/SecaoSeguros.vue';
import HeroiDaOportunidade from '../../components/lista/HeroiDaOportunidade.vue';
import { aindaTem, oQueFalta } from '../../carteira/oportunidades';
import { regrasDasOportunidades } from '../../demo/oportunidades';
import {
  OPORTUNIDADES,
  oportunidadeDe,
  oportunidadesComGente,
} from '../../fonte/gruposDeOportunidade';
import { daCarteira } from './apoio';

// #4144 — o que o cliente ainda não tem com a corretora: a regra, os cartões da
// aba Seguros, o herói da lista e a linha da ficha, com o texto em pt_BR.
withFullI18n('pt_BR');

const seguro = (tipo, mais = {}) => ({
  tipo,
  selo: 'ativo',
  dias: 30,
  segurado: { tipo: 'pessoa', id: 1 },
  ...mais,
});
const DA_EMPRESA = { segurado: { tipo: 'empresa', id: 2 } };

describe('aindaTem, a mesma regra do servidor', () => {
  it.each([
    ['ativo', seguro('auto'), true],
    ['termina hoje', seguro('auto', { dias: 0 }), true],
    ['em renovação', seguro('auto', { selo: 'em_renovacao' }), true],
    ['vencido', seguro('auto', { selo: 'vencido', dias: -1 }), false],
    ['cancelado', seguro('auto', { selo: 'cancelado' }), false],
    [
      'renovado, sem a apólice nova',
      seguro('auto', { selo: 'renovado', dias: -40, apoliceNova: false }),
      true,
    ],
    [
      'renovado, com a apólice nova guardada',
      seguro('auto', { selo: 'renovado', dias: -40, apoliceNova: true }),
      false,
    ],
    [
      'renovado há mais de um ano',
      seguro('auto', { selo: 'renovado', dias: -366, apoliceNova: false }),
      false,
    ],
  ])('%s', (_, item, esperado) => {
    expect(aindaTem(item)).toBe(esperado);
  });
});

describe('oQueFalta', () => {
  it('da pessoa: auto, residencial e vida, menos o que ela tem', () => {
    expect(oQueFalta([seguro('auto')])).toEqual(['residencial', 'vida']);
  });

  it('da empresa: auto, empresarial e vida', () => {
    expect(oQueFalta([seguro('empresarial')], { daEmpresa: true })).toEqual([
      'auto',
      'vida',
    ]);
  });

  it('o seguro de outra corretora conta como "tem fora": não falta', () => {
    expect(
      oQueFalta([seguro('auto'), seguro('residencial', { deFora: true })])
    ).toEqual(['vida']);
  });

  it('o vencido não conta como tem', () => {
    expect(
      oQueFalta([seguro('auto'), seguro('vida', { selo: 'vencido', dias: -3 })])
    ).toEqual(['residencial', 'vida']);
  });

  it('sem nenhum seguro na ficha não diz nada', () => {
    expect(oQueFalta([])).toEqual([]);
  });
});

describe('as regras da demonstração', () => {
  const quais = seguros =>
    Object.entries(regrasDasOportunidades())
      .filter(([, regra]) => regra(seguros))
      .map(([id]) => id);

  it('são as da tela, uma para cada oportunidade', () => {
    expect(Object.keys(regrasDasOportunidades())).toEqual(
      OPORTUNIDADES.map(({ id }) => id)
    );
  });

  it.each([
    [[seguro('auto')], ['auto_sem_residencial']],
    [[seguro('auto'), seguro('residencial', { deFora: true })], []],
    [[seguro('auto', { deFora: true })], []],
    [[seguro('auto'), seguro('residencial')], ['auto_e_residencial_sem_vida']],
    [[seguro('auto', DA_EMPRESA)], ['empresa_auto_sem_empresarial']],
    [[seguro('empresarial', DA_EMPRESA)], ['empresarial_sem_vida']],
  ])('caso %#', (seguros, esperado) => {
    expect(quais(seguros)).toEqual(esperado);
  });
});

describe('os textos', () => {
  it('toda oportunidade tem nome, cartão e frase nos dois idiomas, e fala em "com você"', () => {
    const { GRUPOS } = en.RELACIONAMENTOS_OPORTUNIDADES;
    expect(Object.keys(GRUPOS)).toEqual(
      OPORTUNIDADES.map(({ id }) => id.toUpperCase())
    );
    OPORTUNIDADES.forEach(oportunidade => {
      const w = mount(HeroiDaOportunidade, {
        props: { oportunidade, pessoas: 2 },
      });
      expect(w.text()).toContain('2 clientes têm');
      expect(w.text()).toContain('com você.');
    });
  });
});

describe('os cartões da aba Seguros', () => {
  const montar = oportunidades =>
    mount(OportunidadesDaCarteira, { props: { oportunidades } });

  it('um por oportunidade, com o número, na ordem do servidor; tocar avisa qual', async () => {
    const w = montar([
      { id: 'auto_sem_residencial', pessoas: 1214 },
      { id: 'empresarial_sem_vida', pessoas: 1 },
    ]);
    const cartoes = w.findAll('[data-oportunidade]');

    expect(w.get('h2').text()).toBe('Ofereça mais um seguro');
    expect(cartoes.map(cartao => cartao.text().replace(/\s+/g, ' '))).toEqual([
      '1.214 clientestêm auto e não têm residencial com vocêVer clientes',
      '1 clientetem empresarial e não tem seguro de vida com vocêVer clientes',
    ]);
    await cartoes[1].trigger('click');
    expect(w.emitted('ver')).toEqual([['empresarial_sem_vida']]);
  });

  it('sem ninguém, ou com uma que a tela não conhece, não vira cartão', () => {
    const comGente = { id: 'empresarial_sem_vida', pessoas: 1 };
    expect(
      oportunidadesComGente([
        { id: 'auto_sem_residencial', pessoas: 0 },
        { id: 'do_futuro', pessoas: 3 },
        comGente,
      ])
    ).toEqual([comGente]);
    expect(oportunidadesComGente()).toEqual([]);
  });
});

describe('o herói da oportunidade', () => {
  const montar = props =>
    mount(HeroiDaOportunidade, {
      props: {
        oportunidade: oportunidadeDe('auto_sem_residencial'),
        pessoas: 1214,
        podeCampanha: true,
        podeCards: true,
        ...props,
      },
    });
  const campanha = w => w.find(daCarteira('criar-campanha'));
  const cards = w => w.find(daCarteira('criar-cards-do-grupo'));

  it('diz quantos são e oferece campanha e cards', async () => {
    const w = montar();
    expect(w.text()).toContain(
      '1.214 clientes têm auto e não têm residencial com você.'
    );
    await campanha(w).trigger('click');
    await cards(w).trigger('click');
    expect([w.emitted('campanha'), w.emitted('cards')]).toEqual([[[]], [[]]]);
  });

  it('quem não pode, não vê o botão', () => {
    const soCards = montar({ podeCampanha: false });
    expect([campanha(soCards).exists(), cards(soCards).exists()]).toEqual([
      false,
      true,
    ]);
    const soVe = montar({ podeCampanha: false, podeCards: false });
    expect(soVe.find('button').exists()).toBe(false);
    expect(soVe.text()).toContain('Toque em uma pessoa para ver a ficha');
  });

  it('ninguém pode receber: a campanha sai e fica o próximo passo', () => {
    const w = montar({ ninguemRecebe: true });
    expect(campanha(w).exists()).toBe(false);
    expect(cards(w).exists()).toBe(true);
    expect(w.text()).toContain('Crie cards para a equipe falar com cada um.');

    const semCards = montar({ ninguemRecebe: true, podeCards: false });
    expect(semCards.find('button').exists()).toBe(false);
    expect(semCards.text()).toContain('Toque em uma pessoa');
  });

  it('a frase é o título da tela e recebe o foco ao abrir', () => {
    const w = mount(HeroiDaOportunidade, {
      attachTo: document.body,
      props: {
        oportunidade: oportunidadeDe('auto_sem_residencial'),
        pessoas: 3,
      },
    });
    expect(document.activeElement).toBe(w.get('h1').element);
    w.unmount();
  });

  it('enquanto a lista chega não diz número, e os botões esperam', () => {
    const w = montar({ carregando: true, pessoas: 0 });
    expect(w.text()).toContain('Tem auto, não tem residencial');
    expect(w.text()).not.toContain('0 cliente');
    expect(campanha(w).attributes('disabled')).toBeDefined();
  });

  it('enquanto um botão trabalha só ele fica, para a tela não pular', () => {
    const naCampanha = montar({ fazendo: 'campanha' });
    expect(campanha(naCampanha).attributes('disabled')).toBeDefined();
    expect(cards(naCampanha).exists()).toBe(false);
    expect(campanha(montar({ fazendo: 'cards' })).exists()).toBe(false);
  });

  it('sem ninguém (a busca não achou) não oferece ação', () => {
    expect(montar({ pessoas: 0 }).find('button').exists()).toBe(false);
  });
});

describe('a linha da ficha', () => {
  const montar = props => mount(SecaoSeguros, { props });
  const linha = daCarteira('ainda-nao-tem');

  it('diz o que falta com a corretora', () => {
    const w = montar({ seguros: [seguro('auto')] });
    expect(w.text()).toContain('Hoje não tem com você:');
    expect(
      w.findAll('[data-falta]').map(item => item.attributes('data-falta'))
    ).toEqual(['residencial', 'vida']);
  });

  // #4145: embaixo de "Vida", o "Enviado" de "Mandar seguros" pareceria dele.
  it('"Mandar seguros" fica colado nos seguros, antes do que falta', () => {
    const w = mount(SecaoSeguros, {
      props: { seguros: [seguro('auto')] },
      slots: { 'depois-da-lista': 'MANDAR', rodape: 'RODAPE' },
    });
    const partes = ['MANDAR', 'Hoje não tem com você:', 'RODAPE'];
    const lugares = partes.map(parte => w.text().indexOf(parte));
    expect(lugares).not.toContain(-1);
    expect(lugares).toEqual([...lugares].sort((a, b) => a - b));
  });

  it('tem tudo, ou não tem seguro nenhum: não aparece', () => {
    const tudo = ['auto', 'residencial', 'vida'].map(tipo => seguro(tipo));
    expect(montar({ seguros: tudo }).find(linha).exists()).toBe(false);
    expect(montar({ seguros: [] }).find(linha).exists()).toBe(false);
  });
});
