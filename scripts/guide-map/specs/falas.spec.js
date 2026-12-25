// @vitest-environment node
// As falas da busca (#4082): os pedidos de gente comum que só servem para achar cada explicação.
import { lerPorques, montarFluxo } from '../build.mjs';
import {
  emTexto,
  entradaDe,
  escreverFalas,
  limpar,
  marcaDe,
  pendentes,
} from '../falas.mjs';

const humanos = lerPorques(
  [
    '### macros',
    '- titulo: Criar macros',
    '- intent: Como crio uma macro?',
    '- passos: 1. Abra Macros.',
    '### contas',
    '- titulo: Trocar de conta',
    '- passos: 1. Clique no nome.',
    '### _fora_do_guia',
    '- home: é a casca',
  ].join('\n')
);

const uso = {
  input_tokens: 8000,
  input_tokens_details: { cached_tokens: 0 },
  output_tokens: 1000,
};

const ia = (explicacoes, usage = uso) =>
  vi.fn(
    async () =>
      new Response(
        JSON.stringify({
          usage,
          output: [
            {
              type: 'message',
              content: [
                { type: 'output_text', text: JSON.stringify({ explicacoes }) },
              ],
            },
          ],
        })
      )
  );

const falasDe = (chave, falas) => ({ de: marcaDe(humanos[chave]), falas });

describe('o que falta escrever', () => {
  it('a explicação sem fala e a que mudou, nunca a que está fora do Guia', () => {
    expect(pendentes(humanos, {})).toEqual(['macros', 'contas']);

    const falas = {
      macros: falasDe('macros', ['faz tudo de uma vez']),
      contas: { de: 'outra', falas: ['x'] },
    };
    expect(pendentes(humanos, falas)).toEqual(['contas']);
  });

  it('mudar só a rota ou a porta não pede fala nova', () => {
    const marca = marcaDe(humanos.macros);
    expect(marcaDe({ ...humanos.macros, rota: 'outra' })).toBe(marca);
    expect(marcaDe({ ...humanos.macros, passos: '1. Outro.' })).not.toBe(marca);
  });
});

describe('o pedido à IA', () => {
  it('leva todos os títulos antes, iguais em todo pedido, e só as explicações da vez', () => {
    const uma = entradaDe(humanos, ['macros']);
    const outra = entradaDe(humanos, ['contas']);
    const titulos = uma.split('Escreva os pedidos destas:')[0];

    expect(titulos).toContain('- Criar macros\n- Trocar de conta');
    expect(outra.startsWith(titulos)).toBe(true);
    expect(uma).toContain('Explicação 1\ntitulo: Criar macros');
    expect(uma).not.toContain('Clique no nome');
  });

  it('guarda as falas de cada explicação, com a marca do texto que a IA leu', async () => {
    const buscar = ia([
      { numero: 1, pedidos: ['faz tudo de uma vez', 'botao; que faz varias'] },
      { numero: 2, pedidos: ['passo pra outra empresa'] },
    ]);
    const guardar = vi.fn();
    const { falas, faltam, custo } = await escreverFalas({
      humanos,
      falas: { sumiu: { de: 'x', falas: ['velha'] } },
      chave: 'k',
      buscar,
      guardar,
    });

    expect(falas).toEqual({
      macros: falasDe('macros', [
        'faz tudo de uma vez',
        'botao, que faz varias',
      ]),
      contas: falasDe('contas', ['passo pra outra empresa']),
    });
    expect(faltam).toEqual([]);
    expect(custo).toBeCloseTo(0.0015);
    expect(guardar).toHaveBeenCalledTimes(1);
    expect(buscar).toHaveBeenCalledTimes(1);
  });

  // Quem chama regera o manual depois da falha: nenhum pedido da leva pode guardar falas mais tarde.
  it('a falha de um pedido só sobe depois que os outros da leva guardaram', async () => {
    const muitas = Object.fromEntries(
      Array.from({ length: 18 }, (_v, n) => [`f${n}`, { titulo: `F ${n}` }])
    );
    const certa = ia([{ numero: 1, pedidos: ['oi'] }]);
    const buscar = vi
      .fn(certa)
      .mockImplementationOnce(certa)
      .mockImplementationOnce(async () => new Response('{}', { status: 429 }));
    const guardar = vi.fn();

    await expect(
      escreverFalas({ humanos: muitas, falas: {}, chave: 'k', buscar, guardar })
    ).rejects.toThrow('HTTP 429');
    expect(guardar).toHaveBeenCalledTimes(2);
  });

  it('para antes de passar do teto, e diz o que ficou para a próxima', async () => {
    const muitas = Object.fromEntries(
      Array.from({ length: 40 }, (_v, n) => [`f${n}`, { titulo: `F ${n}` }])
    );
    const buscar = ia([{ numero: 1, pedidos: ['oi'] }], {
      ...uso,
      output_tokens: 98000,
    });
    const { custo, faltam } = await escreverFalas({
      humanos: muitas,
      falas: {},
      chave: 'k',
      teto: 0.2,
      buscar,
    });

    // US$ 0,05 cada: um sozinho, e a leva de quatro já não caberia.
    expect(buscar).toHaveBeenCalledTimes(1);
    expect(custo).toBeLessThanOrEqual(0.2);
    expect(faltam).toHaveLength(39);
  });
});

describe('onde as falas entram', () => {
  it('numa linha do fluxo gerado, e nada muda para quem não tem', () => {
    const sem = montarFluxo('macros', humanos.macros, null);
    const com = montarFluxo('macros', humanos.macros, null, {
      macros: { falas: ['faz tudo', 'de uma vez'] },
    });

    expect(com).toBe(`${sem}\n- falas: faz tudo; de uma vez`);
  });

  it('limpa o separador, a quebra de linha e o repetido', () => {
    expect(limpar([' a; b ', 'c\nd', 'c d', ''])).toEqual(['a, b', 'c d']);
  });

  it('sai na ordem do manual', () => {
    const texto = emTexto(humanos, {
      contas: { de: '1', falas: ['x'] },
      macros: { de: '2', falas: ['y'] },
    });
    expect(Object.keys(JSON.parse(texto))).toEqual(['macros', 'contas']);
  });
});
