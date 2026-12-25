/* eslint-disable no-console -- script de linha de comando: o log do CI é a saída dele */
// As falas da busca do Guia (issue #4082): como gente comum pede ajuda.
//
// O manual fala com as palavras da tela, e quem usa fala com as dela. Quando as
// duas não se encontram, a explicação certa não chega ao Guia. Aqui a IA lê cada
// explicação e escreve os pedidos de quem não conhece os nomes da plataforma.
//
// As falas só servem para ACHAR a explicação: o servidor as tira do texto que o
// Guia lê (Autonomia::Guide::ManualGravado). Não entram no porques.md.
//
// `pnpm guia:falas` escreve só as que faltam e as de explicação que mudou. Sem
// fala, a explicação continua sendo achada pelo título e pelo `intent`: esquecer
// de rodar não trava nada.
import crypto from 'crypto';
import fs from 'fs';
import path from 'path';
import { pathToFileURL } from 'url';
import {
  construir,
  FALAS,
  foraDoGuia,
  lerFalas,
  lerPorques,
} from './build.mjs';
import { pedirAoGpt } from './aprendiz.mjs';

const r = p => path.resolve(process.cwd(), p);

const PORQUES = 'lib/operator_guide/porques.md';
const MODELO = 'gpt-6-luna';
// US$ por milhão de tokens, a mesma tabela de Crm::Ai::Pricing.
const TARIFA = { entrada: 0.125, cache: 0.01, saida: 0.5 };
const TETO_USD = 0.2;
const POR_PEDIDO = 6;
const AO_MESMO_TEMPO = 4;
export const POR_EXPLICACAO = 8;
// O que muda a explicação. Rota e porta mudam sem mudar o assunto.
const CAMPOS = ['titulo', 'intent', 'onde_fica', 'passos', 'gotchas'];

export const INSTRUCOES = [
  'Você escreve como gente comum pede ajuda pelo celular. Quem escreve é dona de uma empresa pequena ou atende os clientes',
  'dela, tem pouco estudo e não conhece os nomes desta plataforma.',
  '',
  `Para cada explicação do manual, escreva ${POR_EXPLICACAO} pedidos diferentes que ela responde.`,
  '',
  '- Curtos, do jeito que se digita: minúscula, abreviação, sem acento, um erro aqui e outro ali.',
  '- Em pelo menos 5 deles, nenhum nome que aparece na tela ou na explicação: use a palavra do dia a dia, ou conte o que',
  '  está acontecendo e o que a pessoa quer resolver.',
  '- Varie de verdade: palavras diferentes para a mesma coisa, e não a mesma frase mexida.',
  '- Cada pedido tem de levar a ESTA explicação, e não a outra da lista de títulos. Quando houver parecidas, ponha o',
  '  detalhe que separa.',
  '- Só o que a explicação responde. Não invente recurso.',
  '- Os que a explicação já traz em `intent` não valem: escreva outros.',
  '- Sem ponto e vírgula dentro do pedido.',
].join('\n');

const ESQUEMA = {
  type: 'object',
  additionalProperties: false,
  required: ['explicacoes'],
  properties: {
    explicacoes: {
      type: 'array',
      items: {
        type: 'object',
        additionalProperties: false,
        required: ['numero', 'pedidos'],
        properties: {
          numero: { type: 'integer' },
          pedidos: { type: 'array', items: { type: 'string' } },
        },
      },
    },
  },
};

export const marcaDe = humano =>
  crypto
    .createHash('sha256')
    .update(JSON.stringify(CAMPOS.map(campo => humano[campo] || '')))
    .digest('hex')
    .slice(0, 12);

const explicacoesDe = humanos =>
  Object.entries(humanos).filter(
    ([chave]) => !foraDoGuia(humanos, chave) && !chave.startsWith('_')
  );

export const pendentes = (humanos, falas) =>
  explicacoesDe(humanos)
    .filter(([chave, humano]) => falas[chave]?.de !== marcaDe(humano))
    .map(([chave]) => chave);

// Uma fala por item, numa linha só, sem o separador do manual.
export const limpar = pedidos => [
  ...new Set(
    pedidos
      .map(pedido => pedido.split(';').join(',').split('\n').join(' ').trim())
      .filter(Boolean)
  ),
];

const emGrupos = (lista, tamanho) =>
  Array.from({ length: Math.ceil(lista.length / tamanho) }, (_vazio, indice) =>
    lista.slice(indice * tamanho, (indice + 1) * tamanho)
  );

const custoDe = uso => {
  const cache = uso?.input_tokens_details?.cached_tokens || 0;
  const entrada = (uso?.input_tokens || 0) - cache;
  return (
    (entrada * TARIFA.entrada +
      cache * TARIFA.cache +
      (uso?.output_tokens || 0) * TARIFA.saida) /
    1e6
  );
};

// A lista de títulos vem primeiro e é igual em todo pedido: o provedor guarda em cache o começo que se repete.
export const entradaDe = (humanos, chaves) =>
  [
    'Títulos de todas as explicações do manual:',
    ...explicacoesDe(humanos).map(
      ([chave, humano]) => `- ${humano.titulo || chave}`
    ),
    '',
    'Escreva os pedidos destas:',
    ...chaves.flatMap((chave, indice) => [
      '',
      `Explicação ${indice + 1}`,
      ...CAMPOS.filter(campo => humanos[chave][campo]).map(
        campo => `${campo}: ${humanos[chave][campo]}`
      ),
    ]),
  ].join('\n');

// -> { falas, custo, faltam }. `guardar` roda a cada grupo: uma falha no meio não perde o que já foi pago.
export const escreverFalas = async ({
  humanos,
  falas,
  chave,
  teto = TETO_USD,
  buscar = fetch,
  guardar = () => {},
}) => {
  const prontas = Object.fromEntries(
    explicacoesDe(humanos)
      .filter(([nome]) => falas[nome])
      .map(([nome]) => [nome, falas[nome]])
  );
  const grupos = emGrupos(pendentes(humanos, falas), POR_PEDIDO);
  let custo = 0;
  let maior = 0;

  const comConta = async (...pedido) => {
    const resposta = await buscar(...pedido);
    if (resposta.ok) {
      const { usage } = await resposta.clone().json();
      const deste = custoDe(usage);
      custo += deste;
      maior = Math.max(maior, deste);
    }
    return resposta;
  };

  const escrever = async nomes => {
    const { explicacoes } = await pedirAoGpt({
      instrucoes: INSTRUCOES,
      entrada: entradaDe(humanos, nomes),
      esquema: ESQUEMA,
      nome: 'falas_da_busca',
      chave,
      modelo: MODELO,
      esforco: 'low',
      buscar: comConta,
    });
    explicacoes.forEach(({ numero, pedidos }) => {
      const nome = nomes[numero - 1];
      const limpas = limpar(pedidos);
      if (nome && limpas.length)
        prontas[nome] = { de: marcaDe(humanos[nome]), falas: limpas };
    });
    guardar(prontas);
  };

  // O primeiro vai sozinho, para deixar a lista de títulos no cache dos outros.
  const levas = [
    grupos.slice(0, 1),
    ...emGrupos(grupos.slice(1), AO_MESMO_TEMPO),
  ];
  // eslint-disable-next-line no-restricted-syntax
  for (const leva of levas) {
    // Só começa a leva que cabe no que resta, contando cada pedido pelo mais caro até aqui.
    if (custo + maior * leva.length > teto) break;
    // eslint-disable-next-line no-await-in-loop
    const saidas = await Promise.allSettled(leva.map(escrever));
    const falha = saidas.find(({ status }) => status === 'rejected');
    if (falha) throw falha.reason;
  }

  return { falas: prontas, custo, faltam: pendentes(humanos, prontas) };
};

// Na ordem do manual, para o arquivo mudar só onde a explicação mudou.
export const emTexto = (humanos, falas) =>
  `${JSON.stringify(
    Object.fromEntries(
      Object.keys(humanos)
        .filter(chave => falas[chave])
        .map(chave => [chave, falas[chave]])
    ),
    null,
    2
  )}\n`;

const executar = async () => {
  const humanos = lerPorques(fs.readFileSync(r(PORQUES), 'utf8'));
  const falas = lerFalas();
  const quantas = pendentes(humanos, falas).length;
  if (!quantas) {
    console.log('Todas as explicações já têm as falas da busca.');
    return;
  }
  const chave = process.env.OPENAI_API_KEY;
  if (!chave) {
    console.error(
      `${quantas} explicação(ões) sem as falas da busca, e falta a OPENAI_API_KEY para escrevê-las.`
    );
    process.exit(1);
  }

  let resultado;
  try {
    resultado = await escreverFalas({
      humanos,
      falas,
      chave,
      guardar: prontas => fs.writeFileSync(r(FALAS), emTexto(humanos, prontas)),
    });
  } finally {
    // Também quando a IA falha no meio: o manual gerado acompanha as falas que já foram guardadas.
    await construir({ escrever: true });
  }
  const { custo, faltam } = resultado;
  console.log(
    `${quantas - faltam.length} de ${quantas} explicações com falas novas, US$ ${custo.toFixed(4)}.`
  );
  if (faltam.length)
    console.log(`Ficaram para a próxima: ${faltam.join(', ')}`);
};

if (
  process.argv[1] &&
  import.meta.url === pathToFileURL(process.argv[1]).href
) {
  await executar();
}
