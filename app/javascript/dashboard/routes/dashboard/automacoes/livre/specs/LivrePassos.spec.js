import { mount } from '@vue/test-utils';
import LivrePassos from '../components/LivrePassos.vue';

// #2500 F7 — os galhos do "decidir" pela travessia única: um por caminho, com o
// nome à vista que a pessoa deu, nunca a chave ("Caminho N" enquanto não tem
// nome), e o "nenhum".
vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (chave, valores) =>
      valores ? `${chave} ${JSON.stringify(valores)}` : chave,
  }),
}));

const CATALOGO = {
  gatilhos: [],
  operadores: [],
  unidades: [],
  valores: [],
  passos: [{ nome: 'mensagem', tipo: 'mensagem', campos: [] }],
};

const montar = (passos, soLeitura = false) =>
  mount(LivrePassos, {
    props: {
      passos,
      listaId: 'raiz',
      catalogo: CATALOGO,
      podeMudar: !soLeitura,
      soLeitura,
    },
    global: { mocks: { $t: chave => chave }, stubs: { Button: true } },
  });

describe('LivrePassos com o decidir', () => {
  it('mostra um galho por caminho, com o nome ou o número, e o nenhum', () => {
    const wrapper = montar([
      {
        id: 'd1',
        tipo: 'decidir',
        caminhos: [
          {
            nome: 'Sinistro',
            chave: 'sinistro',
            descricao: 'batida',
            passos: [],
          },
          { nome: '', chave: '', descricao: 'preço', passos: [] },
        ],
        nenhum: [],
      },
    ]);

    const rotulos = wrapper
      .findAll('[data-galho]')
      .map(galho => galho.text().trim());
    expect(rotulos[0]).toContain('Sinistro');
    expect(rotulos[1]).toContain('AUTOMACAO_LIVRE.RAMOS.CAMINHO {"n":2}');
    expect(rotulos[2]).toContain('AUTOMACAO_LIVRE.RAMOS.NENHUM');
  });
});

describe('LivrePassos com a mensagem comprida', () => {
  const texto = `${'Já vou te atender. '.repeat(6)}Até logo!`;
  const passos = [{ id: 'm1', tipo: 'mensagem', texto: [texto] }];

  it('quem só lê vê a mensagem inteira; quem muda vê o começo', () => {
    expect(montar(passos, true).text()).toContain('Até logo!');
    expect(montar(passos).text()).not.toContain('Até logo!');
  });
});
