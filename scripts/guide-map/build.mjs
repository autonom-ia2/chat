// Gerador do mapa do Guia da Plataforma (issue #534).
//
// O "onde fica" e o "por que importa" são escritos por nós, em
// lib/operator_guide/porques.md. A rota, o endereço e a permissão saem do PRÓPRIO
// roteador do painel — que é justamente o que envelhecia quando tudo era escrito
// à mão. Rode `pnpm guia:build` depois de mexer em rotas ou nas explicações.
//
// Saídas, ambas geradas e nunca editadas à mão:
//   lib/operator_guide/guia-produto.md                    — a base que o Guia ingere
//   app/javascript/dashboard/helper/guideRouteRegistry.js — para onde ele pode levar
//
// Pacote de tradução da conta (#1802): `lib/operator_guide/pacotes/<camada>/porques.md`
// traz só os campos de texto que mudam num fluxo do base, pelo mesmo cabeçalho. Para cada
// camada com arquivo sai `pacotes/<camada>/guia-produto.md`, com o base mesclado camada a
// camada (seguros ← seguros/corretora). Sem a pasta, a saída é a de antes.
import fs from 'fs';
import path from 'path';
import { createServer } from 'vite';
import { JSDOM } from 'jsdom';

const raiz = process.cwd();
const r = p => path.resolve(raiz, p);

const ENTRADA_ROTAS =
  '/app/javascript/dashboard/routes/dashboard/dashboard.routes.js';
const PORQUES = 'lib/operator_guide/porques.md';
// Os pedidos de gente comum que só servem para achar cada explicação (falas.mjs, #4082).
export const FALAS = 'lib/operator_guide/falas.json';
const SAIDA_KB = 'lib/operator_guide/guia-produto.md';
const SAIDA_REGISTRY = 'app/javascript/dashboard/helper/guideRouteRegistry.js';
export const PASTA_PACOTES = 'lib/operator_guide/pacotes';
const ARQUIVO_DO_PACOTE = 'porques.md';
export const SAIDA_DO_PACOTE = 'guia-produto.md';
// O pacote troca só o texto. Rota, gate, cobre e destino saem do roteador e do base.
const CAMPOS_DO_PACOTE = [
  'titulo',
  'intent',
  'onde_fica',
  'perfil',
  'pre_requisitos',
  'passos',
  'gotchas',
];

// Campos que o código sabe e o arquivo humano não repete.
const CAMPOS_GERADOS = ['rota', 'gate'];

// A partir do Node 21 o próprio Node traz um `navigator` global SÓ DE LEITURA
// (tem getter, não tem setter). Atribuir por cima quebra com "Cannot set
// property navigator of #<Object> which has only a getter". Foi assim que o modo
// aprendiz (#537) morreu na primeira execução no CI, que roda Node 24, depois de
// passar em todo teste local com Node 20. `defineProperty` substitui o getter, e
// o Node permite porque ele é `configurable`.
const definirGlobal = (nome, valor) =>
  Object.defineProperty(globalThis, nome, {
    value: valor,
    configurable: true,
    writable: true,
  });

// Alguns módulos da árvore de rotas tocam `window` ao serem importados. O gerador
// roda com o mesmo DOM de mentira que os testes já usam.
export const prepararJanela = () => {
  const dom = new JSDOM('<!doctype html><html><body></body></html>', {
    url: 'https://local.test/',
  });
  definirGlobal('window', dom.window);
  definirGlobal('document', dom.window.document);
  definirGlobal('navigator', dom.window.navigator);
  definirGlobal('location', dom.window.location);
};

// O gerador quer as ROTAS, não a interface: componentes e estilos viram casca vazia.
const cascaVazia = {
  name: 'casca-vazia',
  enforce: 'pre',
  load: id => (/\.(vue|s?css)(\?|$)/.test(id) ? 'export default {}' : null),
};

const ALIASES = {
  vue: 'vue/dist/vue.esm-bundler.js',
  components: r('app/javascript/dashboard/components'),
  next: r('app/javascript/dashboard/components-next'),
  v3: r('app/javascript/v3'),
  dashboard: r('app/javascript/dashboard'),
  helpers: r('app/javascript/shared/helpers'),
  shared: r('app/javascript/shared'),
  assets: r('app/javascript/dashboard/assets'),
  widget: r('app/javascript/widget'),
  survey: r('app/javascript/survey'),
};

export const lerRotas = async () => {
  prepararJanela();
  const servidor = await createServer({
    configFile: false,
    plugins: [cascaVazia],
    resolve: { alias: ALIASES },
    server: { middlewareMode: true },
    optimizeDeps: { noDiscovery: true },
    logLevel: 'silent',
  });
  try {
    const modulo = await servidor.ssrLoadModule(ENTRADA_ROTAS);
    const rotas = [];

    // Rota filha tem caminho relativo ao pai. O endereço que interessa a quem lê o
    // Guia é o inteiro, então o percurso carrega o prefixo.
    const juntar = (prefixo, trecho) => {
      if (!trecho) return prefixo;
      if (trecho.startsWith('/')) return trecho;
      return `${prefixo.replace(/\/$/, '')}/${trecho}`;
    };

    const percorrer = (lista, prefixo = '') =>
      (lista || []).forEach(rota => {
        const caminho = juntar(prefixo, rota.path);
        if (rota.name) {
          rotas.push({
            nome: rota.name,
            caminho,
            papeis: rota.meta?.permissions || null,
            flag: rota.meta?.featureFlag || null,
          });
        }
        percorrer(rota.children, caminho);
      });
    percorrer(modulo.default?.routes || modulo.routes);
    return rotas;
  } finally {
    await servidor.close();
  }
};

// O arquivo humano usa o mesmo formato do KB: um bloco por fluxo, e o cabeçalho
// do bloco é o nome curto do fluxo. A tela vem no campo `rota`.
export const lerPorques = texto => {
  const blocos = texto.split(/^(?=### )/m).filter(b => b.startsWith('### '));
  const fluxos = {};
  const repetidos = [];

  blocos.forEach(bloco => {
    const linhas = bloco.split('\n');
    const chave = linhas[0].replace(/^###\s*/, '').trim();
    if (fluxos[chave]) repetidos.push(chave);
    const campos = {};
    linhas.slice(1).forEach(linha => {
      const encontrado = linha.match(/^- ([a-z_]+):\s*(.*)$/);
      if (encontrado) campos[encontrado[1]] = encontrado[2].trim();
    });
    fluxos[chave] = campos;
  });

  // Copiar um bloco e esquecer de renomear é o erro que este formato convida, e o
  // efeito seria um fluxo sumir do Guia sem ninguém notar.
  if (repetidos.length) {
    throw new Error(
      `porques.md tem blocos repetidos: ${repetidos.join(', ')}. Cada fluxo precisa de um nome próprio.`
    );
  }

  return fluxos;
};

// Telas que não são do produto para o cliente — recurso do Chatwoot que não
// usamos, tela de sistema, casca de roteamento. Declaradas no bloco
// `_fora_do_guia`, uma por linha, com o motivo escrito ao lado.
const FORA_DO_GUIA = '_fora_do_guia';

// Exportada para o conferir.mjs da Central de Ajuda (#614) reaproveitar — mesmo critério
// de "tela fora do Guia" usado aqui, sem duplicar a regra.
export const foraDoGuia = (humanos, nome) => {
  const bloco = humanos[FORA_DO_GUIA];
  if (!bloco) return false;

  return Object.entries(bloco).some(([chave, _motivo]) => {
    if (chave === nome) return true;
    return chave.endsWith('_') && nome.startsWith(chave);
  });
};

const descreverPorta = rota => {
  const partes = [];
  if (rota.flag) partes.push(`feature flag \`${rota.flag}\``);
  if (rota.papeis?.length) {
    partes.push(`papel ${rota.papeis.map(p => `\`${p}\``).join(' ou ')}`);
  }
  return partes.length ? partes.join('; ') : 'sem restrição declarada na rota';
};

export const lerFalas = () =>
  fs.existsSync(r(FALAS)) ? JSON.parse(fs.readFileSync(r(FALAS), 'utf8')) : {};

export const montarFluxo = (chave, humano, rota, falas = {}) => {
  const linhas = [`### ${humano.titulo || chave}`];
  const campo = (nome, valor) => {
    if (valor) linhas.push(`- ${nome}: ${valor}`);
  };
  campo('intent', humano.intent);
  campo('onde_fica', humano.onde_fica);
  if (rota) {
    linhas.push(`- rota: \`${rota.nome}\` - \`${rota.caminho}\``);
    linhas.push(`- gate: ${descreverPorta(rota)}`);
  }
  // As outras telas que este fluxo também atende. O Guia recebe sempre os
  // fluxos da tela em que a pessoa está, e esta linha é como ele os acha.
  campo('cobre', humano.cobre);
  // O que a instalação pode desligar: sem isso ligado, o servidor tira o fluxo do Guia
  // (Autonomia::Guide::FluxosLigados).
  campo('depende_de', humano.depende_de);
  campo('perfil', humano.perfil);
  campo('pre_requisitos', humano.pre_requisitos);
  campo('passos', humano.passos);
  campo('gotchas', humano.gotchas);
  campo('diagnostic', humano.diagnostic);
  campo('leitura', humano.leitura);
  // nav_target escrito à mão sai literal: ele carrega coisas que o gerador não
  // inventaria — o parâmetro de uma tela (`integration_id=...`) ou um travessão,
  // que quer dizer "este fluxo não leva a lugar nenhum". Encrasar por conta
  // própria transformaria o travessão num nome de rota.
  if (humano.nav_target) {
    linhas.push(`- nav_target: ${humano.nav_target}`);
  } else {
    linhas.push(`- nav_target: \`${rota?.nome || chave}\``);
  }
  campo('highlight', humano.highlight);
  // O servidor tira esta linha do texto que o Guia lê: ela só serve para achar.
  campo('falas', falas[chave]?.falas.join('; '));
  return linhas.join('\n');
};

const montarKb = fluxos =>
  [
    `# Guia da Plataforma Autonom.ia — base de conhecimento (${fluxos.length} fluxos)`,
    '',
    '> ARQUIVO GERADO por `pnpm guia:build`. Não edite à mão: a rota, o endereço e a',
    '> permissão saem do roteador do painel, e o texto humano fica em',
    '> `lib/operator_guide/porques.md`. Editar aqui é trabalho perdido no próximo build.',
    '',
    `Cada bloco é um fluxo: intent (perguntas), onde fica, ${CAMPOS_GERADOS.join(' e ')} (do código), perfil, pré-requisitos, passos, gotchas, nav_target, falas (só para a busca).`,
    '',
    fluxos.join('\n\n'),
    '',
  ].join('\n');

const montarRegistry = (rotas, featuresEscritas = {}) => {
  const nomes = [...new Set(rotas.map(rota => rota.nome))].sort();

  // Nem toda exigência está no `meta` da rota: algumas telas checam a feature num
  // `beforeEnter` ou dentro do componente, e o roteador não conta isso. Para essas,
  // a exigência é declarada no bloco do fluxo em porques.md (`- feature: sla`).
  const features = new Map(
    rotas.filter(rota => rota.flag).map(rota => [rota.nome, rota.flag])
  );
  Object.entries(featuresEscritas).forEach(([nome, flag]) => {
    if (nomes.includes(nome)) features.set(nome, flag);
  });
  const comFlag = [...features.entries()].sort((a, b) =>
    a[0].localeCompare(b[0])
  );

  return [
    '// Guia da Plataforma — rotas para onde ele pode levar o usuário.',
    '//',
    '// ARQUIVO GERADO por `pnpm guia:build` a partir do roteador do painel. Não edite à mão.',
    '// Defesa em profundidade: o Guia só sugere navegação a partir do mapa, e o painel só',
    '// navega se o nome estiver AQUI E resolver no roteador E a pessoa tiver permissão.',
    'export const GUIDE_ROUTE_REGISTRY = new Set([',
    ...nomes.map(nome => `  '${nome}',`),
    ']);',
    '',
    '// Telas que dependem de uma feature: sem ela ligada na conta, o Guia não oferece o',
    '// botão — o backend negaria a tela e a pessoa cairia num beco.',
    'export const GUIDE_ROUTE_FEATURES = {',
    ...comFlag.map(([nome, flag]) => `  ${nome}: '${flag}',`),
    '};',
    '',
    'export const isGuideRoute = name => GUIDE_ROUTE_REGISTRY.has(name);',
    '',
    'export const guideRouteFeature = name => GUIDE_ROUTE_FEATURES[name] || null;',
    '',
    'export default GUIDE_ROUTE_REGISTRY;',
    '',
  ].join('\n');
};

// #934 — tela com seleção em lote (importa uma barra de ação em lote) que não
// diz ao Guia o que está selecionado. É aviso, não falha: o lembrete é para quem
// mexe na tela. A própria barra (arquivo ou pasta com "Bulk" no nome) não conta.
const MARCAS_DE_SELECAO = ['BulkAction', 'BulkSelect'];

const temSelecao = texto =>
  texto
    .split('\n')
    .some(
      linha =>
        linha.startsWith('import ') &&
        linha.includes('.vue') &&
        MARCAS_DE_SELECAO.some(marca => linha.includes(marca))
    );

export const telasSemContexto = (pasta = r('app/javascript/dashboard')) =>
  fs
    .readdirSync(pasta, { recursive: true })
    .filter(arquivo => arquivo.endsWith('.vue') && !arquivo.includes('Bulk'))
    .filter(arquivo => {
      const texto = fs.readFileSync(path.join(pasta, arquivo), 'utf8');
      return temSelecao(texto) && !texto.includes('declararContexto(');
    })
    .sort();

// Camadas com arquivo de pacote, da mais geral para a mais específica.
export const camadasComPacote = () => {
  if (!fs.existsSync(r(PASTA_PACOTES))) return [];
  return fs
    .readdirSync(r(PASTA_PACOTES), { recursive: true })
    .filter(arquivo => path.basename(arquivo) === ARQUIVO_DO_PACOTE)
    .map(arquivo => path.dirname(arquivo).split(path.sep).join('/'))
    .sort(
      (a, b) => a.split('/').length - b.split('/').length || a.localeCompare(b)
    );
};

const lerPacote = (camada, humanos) => {
  const arquivo = `${PASTA_PACOTES}/${camada}/${ARQUIVO_DO_PACOTE}`;
  const pacote = lerPorques(fs.readFileSync(r(arquivo), 'utf8'));
  Object.entries(pacote).forEach(([chave, campos]) => {
    if (!humanos[chave] || chave === FORA_DO_GUIA) {
      throw new Error(
        `${arquivo}: o fluxo "${chave}" não existe em ${PORQUES}.`
      );
    }
    const proibidos = Object.keys(campos).filter(
      campo => !CAMPOS_DO_PACOTE.includes(campo)
    );
    if (proibidos.length) {
      throw new Error(
        `${arquivo}: o fluxo "${chave}" traz ${proibidos.join(', ')}. O pacote só troca ${CAMPOS_DO_PACOTE.join(', ')}.`
      );
    }
  });
  return pacote;
};

// seguros/corretora herda o que seguros trocou e troca por cima.
const humanosDoPacote = (camada, humanos, pacotes) =>
  camada
    .split('/')
    .map((_parte, indice, partes) => partes.slice(0, indice + 1).join('/'))
    .filter(nivel => pacotes[nivel])
    .reduce(
      (acumulado, nivel) =>
        Object.fromEntries(
          Object.entries(acumulado).map(([chave, campos]) => [
            chave,
            { ...campos, ...(pacotes[nivel][chave] || {}) },
          ])
        ),
      humanos
    );

const montarFluxos = (humanos, porNome, falas) =>
  Object.entries(humanos)
    .filter(([chave]) => chave !== FORA_DO_GUIA)
    .map(([chave, humano]) =>
      montarFluxo(chave, humano, porNome.get(humano.rota), falas)
    );

export const construir = async ({ escrever = true } = {}) => {
  const rotas = await lerRotas();
  const porNome = new Map(rotas.map(rota => [rota.nome, rota]));
  const humanos = lerPorques(fs.readFileSync(r(PORQUES), 'utf8'));
  const falas = lerFalas();

  // Vários fluxos podem ensinar coisas diferentes na MESMA tela, então a chave do
  // bloco é o nome do fluxo e a tela vem no campo `rota`.
  const fluxos = [];
  const semRota = [];
  const rotasExplicadas = new Set();
  Object.entries(humanos).forEach(([chave, humano]) => {
    if (chave === FORA_DO_GUIA) return;
    const rota = porNome.get(humano.rota);
    if (rota) rotasExplicadas.add(rota.nome);
    else semRota.push(chave);
    fluxos.push(montarFluxo(chave, humano, rota, falas));
  });

  // Um fluxo explica mais de uma tela quando elas são etapas do mesmo caminho
  // (o assistente de criar caixa) ou a mesma tela filtrada (conversas por time,
  // por etiqueta). `cobre:` declara isso, para não inventar fluxo por rota.
  Object.values(humanos).forEach(humano => {
    (humano.cobre || '')
      .split(',')
      .map(nome => nome.trim())
      .filter(Boolean)
      .forEach(nome => rotasExplicadas.add(nome));
  });

  const semExplicacao = rotas
    .filter(rota => !rotasExplicadas.has(rota.nome))
    .filter(rota => !foraDoGuia(humanos, rota.nome))
    .map(rota => rota.nome);

  // Exigências de feature que o roteador não declara, escritas no bloco do fluxo.
  const featuresEscritas = Object.fromEntries(
    Object.values(humanos)
      .filter(humano => humano.feature && humano.rota)
      .map(humano => [humano.rota, humano.feature])
  );

  const kb = montarKb(fluxos);
  const registry = montarRegistry(rotas, featuresEscritas);

  const camadas = camadasComPacote();
  const lidos = Object.fromEntries(
    camadas.map(camada => [camada, lerPacote(camada, humanos)])
  );
  const pacotes = Object.fromEntries(
    camadas.map(camada => [
      camada,
      montarKb(
        montarFluxos(humanosDoPacote(camada, humanos, lidos), porNome, falas)
      ),
    ])
  );

  if (escrever) {
    fs.writeFileSync(r(SAIDA_KB), kb);
    fs.writeFileSync(r(SAIDA_REGISTRY), registry);
    Object.entries(pacotes).forEach(([camada, texto]) =>
      fs.writeFileSync(
        r(`${PASTA_PACOTES}/${camada}/${SAIDA_DO_PACOTE}`),
        texto
      )
    );
  }

  return {
    kb,
    registry,
    pacotes,
    fluxos: fluxos.length,
    rotas: rotas.length,
    // As telas em si, e não só a contagem: o modo aprendiz (#537) compara o
    // mapa de dois deploys e precisa saber quais entraram e quais saíram.
    telas: rotas,
    humanos,
    semExplicacao,
    semRota,
    semContexto: telasSemContexto(),
  };
};

if (process.argv[1] && process.argv[1].endsWith('build.mjs')) {
  const resultado = await construir();
  console.log(
    `fluxos: ${resultado.fluxos} | rotas no mapa: ${resultado.rotas}`
  );
  console.log(`telas sem explicação: ${resultado.semExplicacao.length}`);
  console.log(
    `explicações sem rota: ${resultado.semRota.length}${
      resultado.semRota.length ? ` (${resultado.semRota.join(', ')})` : ''
    }`
  );
  if (resultado.semContexto.length) {
    console.log(
      `aviso: telas com seleção que não dizem ao Guia o que está selecionado (declararContexto): ${resultado.semContexto.length}\n${resultado.semContexto.map(arquivo => `  - ${arquivo}`).join('\n')}`
    );
  }
}
