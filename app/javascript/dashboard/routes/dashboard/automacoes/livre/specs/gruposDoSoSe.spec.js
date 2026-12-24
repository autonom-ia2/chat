import { mount } from '@vue/test-utils';
import { describe, expect, it, vi } from 'vitest';
import LivreSoSe from '../components/LivreSoSe.vue';
import LivreResumoDasCondicoes from '../components/LivreResumoDasCondicoes.vue';
import {
  caminhoDaChave,
  colocar,
  contar,
  linhasDoEnsaio,
  noCaminho,
  porGrupo,
  raiz,
  resumo,
  tirar,
  tirarGrupo,
  trocarModoDoGrupo,
  trocarModoDoTopo,
} from '../condicoes';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (chave, valores) =>
      valores ? `${chave} ${JSON.stringify(valores)}` : chave,
  }),
}));

const cond = (campo, op, valor) => ({ campo: { $valor: campo }, op, valor });
const FORA = cond('conversa.no_horario', 'igual', false);
const AUTO = cond('card.anuncio', 'contem', 'auto');
const CAMINHAO = cond('card.anuncio', 'contem', 'caminhão');

describe('condicoes: ler a lista em duas camadas', () => {
  it('lista solta é "todas"', () => {
    expect(raiz([FORA, AUTO])).toEqual({ modo: 'todas', itens: [FORA, AUTO] });
    expect(raiz([])).toEqual({ modo: 'todas', itens: [] });
  });

  it('um grupo "ou" sozinho vale como o topo "pelo menos uma"', () => {
    expect(raiz([{ alguma: [AUTO, CAMINHAO] }])).toEqual({
      modo: 'alguma',
      itens: [AUTO, CAMINHAO],
    });
  });

  it('um grupo "e" sozinho lê como o topo "todas"', () => {
    expect(raiz([{ todas: [FORA, AUTO] }])).toEqual({
      modo: 'todas',
      itens: [FORA, AUTO],
    });
  });

  it('grupo fundo demais não vira o topo (segue como frase)', () => {
    const fundo = { alguma: [{ todas: [{ todas: [AUTO] }] }] };
    expect(raiz([fundo])).toEqual({ modo: 'todas', itens: [fundo] });
  });

  it('conta as condições, dentro dos grupos também', () => {
    expect(contar([FORA, { alguma: [AUTO, CAMINHAO] }])).toBe(3);
  });
});

describe('condicoes: montar pela tela', () => {
  it('o caso real: fora do horário e (auto ou caminhão)', () => {
    let filtros = colocar([], [-1], FORA);
    filtros = porGrupo(filtros, AUTO);
    filtros = colocar(filtros, [1, -1], CAMINHAO);

    expect(filtros).toEqual([FORA, { alguma: [AUTO, CAMINHAO] }]);
    expect(raiz(filtros).modo).toBe('todas');
  });

  it('o grupo novo começa com a escolha contrária à do topo', () => {
    const emOu = trocarModoDoTopo([FORA, AUTO], 'alguma');
    expect(emOu).toEqual([{ alguma: [FORA, AUTO] }]);
    expect(porGrupo(emOu, CAMINHAO)).toEqual([
      { alguma: [FORA, AUTO, { todas: [CAMINHAO] }] },
    ]);
  });

  it('troca a escolha de um grupo sem mexer nas linhas', () => {
    const filtros = [FORA, { alguma: [AUTO, CAMINHAO] }];
    expect(trocarModoDoGrupo(filtros, 1, 'todas')).toEqual([
      FORA,
      { todas: [AUTO, CAMINHAO] },
    ]);
  });

  it('troca uma condição de dentro do grupo', () => {
    const filtros = [FORA, { alguma: [AUTO, CAMINHAO] }];
    const outra = cond('card.anuncio', 'contem', 'moto');
    expect(colocar(filtros, [1, 0], outra)).toEqual([
      FORA,
      { alguma: [outra, CAMINHAO] },
    ]);
  });

  it('tirar a última do grupo leva o grupo (grupo vazio quebraria o motor)', () => {
    const filtros = [FORA, { alguma: [AUTO] }];
    expect(tirar(filtros, [1, 0])).toEqual([FORA]);
    expect(tirar([FORA, { alguma: [AUTO, CAMINHAO] }], [1, 0])).toEqual([
      FORA,
      { alguma: [CAMINHAO] },
    ]);
  });

  it('tira o grupo inteiro e a condição do topo', () => {
    const filtros = [FORA, { alguma: [AUTO, CAMINHAO] }];
    expect(tirarGrupo(filtros, 1)).toEqual([FORA]);
  });

  it('tirar a condição do topo que sobrou deixa o grupo no topo "todas", sem virar o topo', () => {
    const lista = tirar([FORA, { alguma: [AUTO, CAMINHAO] }], [0]);

    expect(lista).toEqual([{ todas: [{ alguma: [AUTO, CAMINHAO] }] }]);
    expect(raiz(lista)).toEqual({
      modo: 'todas',
      itens: [{ alguma: [AUTO, CAMINHAO] }],
    });
  });

  it('trocar o topo desmancha o grupo de mesma escolha, sem inverter o que ele fazia', () => {
    // A e (B ou C), com o topo em "pelo menos uma": A ou B ou C.
    const lista = trocarModoDoTopo(
      [FORA, { alguma: [AUTO, CAMINHAO] }],
      'alguma'
    );

    expect(lista).toEqual([{ alguma: [FORA, AUTO, CAMINHAO] }]);
  });

  it('trocar o topo de volta desmancha o grupo "e" e deixa o grupo de escolha contrária', () => {
    const emOu = [{ alguma: [FORA, { todas: [AUTO, CAMINHAO] }] }];

    expect(trocarModoDoTopo(emOu, 'todas')).toEqual([FORA, AUTO, CAMINHAO]);
    expect(
      trocarModoDoTopo([FORA, { todas: [AUTO, CAMINHAO] }], 'alguma')
    ).toEqual([{ alguma: [FORA, { todas: [AUTO, CAMINHAO] }] }]);
  });

  it('nunca devolve grupo vazio', () => {
    expect(tirar([{ alguma: [AUTO] }], [0])).toEqual([]);
    expect(trocarModoDoTopo([], 'alguma')).toEqual([]);
  });

  it('acha a condição pelo caminho', () => {
    const filtros = [FORA, { alguma: [AUTO, CAMINHAO] }];
    expect(noCaminho(filtros, [1, 1])).toEqual(CAMINHAO);
    expect(noCaminho(filtros, [0])).toEqual(FORA);
    expect(noCaminho(filtros, [5])).toBeNull();
  });
});

describe('condicoes: a chave da URL', () => {
  it('lê as formas que a tela monta', () => {
    expect(caminhoDaChave('novo')).toEqual({ caminho: [-1] });
    expect(caminhoDaChave('grupo')).toEqual({ caminho: [-1], grupo: true });
    expect(caminhoDaChave('3')).toEqual({ caminho: [3] });
    expect(caminhoDaChave('3.1')).toEqual({ caminho: [3, 1] });
    expect(caminhoDaChave('3.novo')).toEqual({ caminho: [3, -1] });
  });

  it('recusa o que não é caminho', () => {
    expect(caminhoDaChave('x')).toBeNull();
    expect(caminhoDaChave('1.2.3')).toBeNull();
  });
});

describe('condicoes: o ensaio por condição', () => {
  const filtros = [FORA, { alguma: [AUTO, CAMINHAO] }];

  it('casa o resultado com a lista, também dentro do grupo', () => {
    const detalhes = [
      { passou: true },
      { passou: false, filhas: [{ passou: false }, { passou: false }] },
    ];
    expect(linhasDoEnsaio(filtros, detalhes)).toEqual([
      { condicao: FORA, passou: true, nivel: 0 },
      { modo: 'alguma', passou: false, nivel: 0 },
      { condicao: AUTO, passou: false, nivel: 1 },
      { condicao: CAMINHAO, passou: false, nivel: 1 },
    ]);
  });

  it('se a forma não bate, não inventa linhas', () => {
    expect(linhasDoEnsaio(filtros, [{ passou: true }])).toEqual([]);
    expect(linhasDoEnsaio(filtros, undefined)).toEqual([]);
    expect(
      linhasDoEnsaio(filtros, [{ passou: true }, { passou: false }])
    ).toEqual([]);
  });
});

const CATALOGO = {
  operadores: [
    { op: 'igual', pede_valor: true, frase: 'IGUAL' },
    { op: 'contem', pede_valor: true, frase: 'CONTEM' },
  ],
  valores: [
    { caminho: 'conversa.no_horario', frase: 'NO_HORARIO' },
    { caminho: 'card.anuncio', frase: 'ANUNCIO' },
  ],
  passos: [],
  gatilhos: [],
};
const montar = (filtros, extra = {}) =>
  mount(LivreSoSe, {
    props: { filtros, catalogo: CATALOGO, podeMudar: true, ...extra },
    global: {
      mocks: { $t: chave => chave },
      stubs: { ChoiceSelect: true, Button: true },
    },
  });

describe('LivreSoSe', () => {
  it('sem condição diz "sempre" e só oferece pôr uma', () => {
    const wrapper = montar([]);

    expect(wrapper.text()).toContain('AUTOMACAO_LIVRE.CONFIRA.SEM_CONDICAO');
    expect(wrapper.find('[data-por-grupo]').exists()).toBe(false);
    expect(wrapper.find('[data-modo-do-topo]').exists()).toBe(false);
  });

  it('uma condição só: sem escolha de "e"/"ou" e sem resumo', () => {
    const wrapper = montar([FORA]);

    expect(wrapper.find('[data-modo-do-topo]').exists()).toBe(false);
    expect(wrapper.findComponent(LivreResumoDasCondicoes).exists()).toBe(false);
    expect(wrapper.find('[data-por-grupo]').exists()).toBe(true);
  });

  it('duas condições: escolhe "todas / pelo menos uma" e emite a troca', async () => {
    const wrapper = montar([FORA, AUTO]);
    const escolha = wrapper
      .find('[data-modo-do-topo]')
      .findComponent({ name: 'ChoiceSelect' });

    expect(escolha.props('options').map(o => o.value)).toEqual([
      'todas',
      'alguma',
    ]);
    await escolha.vm.$emit('update:modelValue', 'alguma');
    expect(wrapper.emitted('modo')[0][0]).toEqual({
      onde: 'topo',
      modo: 'alguma',
    });
  });

  it('o grupo mostra as linhas, o "Alterar" de cada uma e a escolha dele', async () => {
    const wrapper = montar([FORA, { alguma: [AUTO, CAMINHAO] }]);
    const grupo = wrapper.find('[data-grupo]');

    expect(grupo.findAll('[data-filtro]')).toHaveLength(2);
    expect(grupo.find('[data-grupo-uma-linha]').exists()).toBe(false);
    await grupo
      .findComponent('[data-modo-do-grupo]')
      .vm.$emit('update:modelValue', 'todas');
    expect(wrapper.emitted('modo')[0][0]).toEqual({ onde: 1, modo: 'todas' });
    // Tirar o grupo pergunta antes, ali mesmo; "Deixar como está" volta atrás.
    await grupo.findComponent('[data-tirar-grupo]').vm.$emit('click');
    expect(wrapper.emitted('tirarGrupo')).toBeUndefined();
    await wrapper.findComponent('[data-tirar-grupo-nao]').vm.$emit('click');
    expect(wrapper.find('[data-confirmar-tirar-grupo]').exists()).toBe(false);
    await grupo.findComponent('[data-tirar-grupo]').vm.$emit('click');
    expect(wrapper.find('[data-confirmar-tirar-grupo]').exists()).toBe(true);
    await wrapper.findComponent('[data-tirar-grupo-sim]').vm.$emit('click');
    expect(wrapper.emitted('tirarGrupo')[0]).toEqual([1]);
  });

  it('a dica de grupo some quando já há um grupo e muda com o topo', () => {
    const sem = montar([FORA, AUTO]);
    expect(sem.find('[data-dica-do-grupo]').text()).toBe(
      'AUTOMACAO_LIVRE.E_OU.GRUPO_DICA_E'
    );
    const ou = montar([{ alguma: [FORA, AUTO] }]);
    expect(ou.find('[data-dica-do-grupo]').text()).toBe(
      'AUTOMACAO_LIVRE.E_OU.GRUPO_DICA_OU'
    );
    const com = montar([FORA, { alguma: [AUTO, CAMINHAO] }]);
    expect(com.find('[data-dica-do-grupo]').exists()).toBe(false);
  });

  it('grupo de uma linha só avisa e diz como seguir, sem escolha', () => {
    const grupo = montar([FORA, { alguma: [AUTO] }]).find('[data-grupo]');

    expect(grupo.find('[data-grupo-uma-linha]').text()).toBe(
      'AUTOMACAO_LIVRE.E_OU.GRUPO_UMA_LINHA'
    );
    expect(grupo.find('[data-modo-do-grupo]').exists()).toBe(false);
    expect(grupo.find('[data-adicionar-no-grupo]').exists()).toBe(true);
  });

  it('quem só olha não vê botão nem escolha', () => {
    const wrapper = montar([FORA, { alguma: [AUTO, CAMINHAO] }], {
      podeMudar: false,
      soLeitura: true,
    });

    // Uma frase só, sem repetir cada condição embaixo.
    expect(wrapper.find('[data-resumo-das-condicoes]').exists()).toBe(true);
    expect(wrapper.find('[data-filtro]').exists()).toBe(false);
    expect(wrapper.find('[data-modo-do-topo]').exists()).toBe(false);
    expect(wrapper.find('[data-por-grupo]').exists()).toBe(false);
    expect(wrapper.find('[data-adicionar-condicao]').exists()).toBe(false);
    expect(wrapper.find('[data-tirar-grupo]').exists()).toBe(false);
    expect(wrapper.find('[data-dica-do-grupo]').exists()).toBe(false);
    expect(wrapper.findComponent({ name: 'ChoiceSelect' }).exists()).toBe(
      false
    );
  });

  it('no editor, enquanto salva, as linhas ficam no lugar', async () => {
    const wrapper = montar([FORA, AUTO]);
    await wrapper.setProps({ podeMudar: false });

    expect(wrapper.findAll('[data-filtro]')).toHaveLength(2);
  });

  it('grupo que o Guia monta fundo demais fica como uma frase, editável só por inteiro', () => {
    const fundo = { alguma: [{ todas: [{ todas: [AUTO] }] }] };
    const wrapper = montar([FORA, fundo]);

    expect(wrapper.find('[data-grupo]').exists()).toBe(false);
    expect(wrapper.findAll('[data-filtro]')).toHaveLength(2);
  });
});

describe('LivreResumoDasCondicoes', () => {
  it('põe "e" e "ou" em destaque, o grupo numa peça só', () => {
    const wrapper = mount(LivreResumoDasCondicoes, {
      props: {
        filtros: [FORA, { alguma: [AUTO, CAMINHAO] }],
        catalogo: CATALOGO,
      },
      global: { mocks: { $t: chave => chave } },
    });
    const ligacoes = wrapper.findAll('[data-ligacao]').map(item => item.text());

    expect(ligacoes).toEqual([
      'AUTOMACAO_LIVRE.E_OU.LIGACAO_E',
      'AUTOMACAO_LIVRE.E_OU.LIGACAO_OU',
    ]);
    expect(wrapper.findAll('[data-resumo-grupo]')).toHaveLength(1);
    // Quem ouve a tela sabe onde o grupo começa e onde termina.
    const grupo = wrapper.find('[data-resumo-grupo]').text();
    expect(grupo).toContain('AUTOMACAO_LIVRE.E_OU.GRUPO_ABRE');
    expect(grupo).toContain('AUTOMACAO_LIVRE.E_OU.GRUPO_FECHA');
    expect(wrapper.text()).not.toContain('(');
  });

  it('depois do "e", só o nome do nosso catálogo vira minúscula', () => {
    const catalogo = {
      ...CATALOGO,
      valores: [
        ...CATALOGO.valores,
        { caminho: 'ia.canal', rotulo: 'WhatsApp usado' },
      ],
    };
    const wrapper = mount(LivreResumoDasCondicoes, {
      props: {
        filtros: [AUTO, FORA, cond('ia.canal', 'igual', 'x')],
        catalogo,
      },
      global: { mocks: { $t: chave => chave } },
    });

    expect(wrapper.text()).toContain('aUTOMACAO_LIVRE.FRASES.PRONTAS');
    expect(wrapper.text()).toContain('LIGACAO_EAUTOMACAO_LIVRE.FRASES.');
  });

  it('resumo: topo em "ou" com um grupo "e"', () => {
    const frase = condicao => condicao.valor;
    expect(
      resumo([{ alguma: [AUTO, { todas: [FORA, CAMINHAO] }] }], frase)
    ).toEqual({
      modo: 'alguma',
      partes: [
        { frase: 'auto' },
        {
          grupo: {
            modo: 'todas',
            partes: [{ frase: false }, { frase: 'caminhão' }],
          },
        },
      ],
    });
  });
});
