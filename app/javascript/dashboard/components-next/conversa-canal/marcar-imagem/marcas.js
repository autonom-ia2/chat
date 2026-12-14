// As marcas feitas por cima da imagem (#3328): círculo, seta, risco livre e texto.
// Cada marca guarda os pontos em pixels da imagem original. A mesma função desenha na
// tela e no arquivo final, então o que a pessoa vê é o que sai.

export const FERRAMENTAS = Object.freeze({
  CIRCULO: 'circulo',
  SETA: 'seta',
  CANETA: 'caneta',
  TEXTO: 'texto',
});

// `contorno`: linha fina em volta da marca, para ela aparecer em fundo claro e escuro.
export const CORES = Object.freeze([
  { nome: 'VERMELHO', valor: '#E11D2E', contorno: '#FFFFFF' },
  { nome: 'AMARELO', valor: '#FFC400', contorno: '#3A2D00' },
  { nome: 'AZUL', valor: '#1463E0', contorno: '#FFFFFF' },
  { nome: 'PRETO', valor: '#111111', contorno: '#FFFFFF' },
]);

const FONTE = 'Inter, system-ui, sans-serif';

const limitar = (valor, minimo, maximo) =>
  Math.min(Math.max(valor, minimo), maximo);

// Traço e letra acompanham o tamanho da imagem. O lado menor segura os dois em imagem
// muito comprida (conversa inteira no celular, linha de planilha).
export const medidasDaMarca = ({ largura, altura }) => {
  const maior = Math.max(largura, altura);
  const menor = Math.min(largura, altura);
  return {
    traco: Math.max(2, Math.min(maior * 0.006, menor * 0.02)),
    letra: Math.max(10, Math.min(maior * 0.04, menor * 0.14)),
  };
};

// Ponto da tela -> ponto da imagem. Fora da imagem, fica na borda.
export const pontoNaImagem = ({ x, y }, caixa, { largura, altura }) => ({
  x: limitar(((x - caixa.left) / caixa.width) * largura, 0, largura),
  y: limitar(((y - caixa.top) / caixa.height) * altura, 0, altura),
});

const distancia = (a, b) => Math.hypot(a.x - b.x, a.y - b.y);

// Tamanho da forma colocada com um toque só ou pelo teclado.
const tamanhoPadrao = ({ largura, altura }) =>
  Math.min(Math.max(largura, altura) * 0.12, Math.min(largura, altura) * 0.3);

// Forma inteira a partir de um ponto: o círculo em volta dele, a seta apontando para ele
// (a cauda vem do lado onde há mais espaço).
export const marcaNoPonto = ({ tipo, cor, ponto, imagem }) => {
  const lado = tamanhoPadrao(imagem);
  if (tipo === FERRAMENTAS.SETA) {
    const dx = ponto.x > imagem.largura / 2 ? -lado : lado;
    const dy = ponto.y > imagem.altura / 2 ? -lado : lado;
    return {
      tipo,
      cor,
      inicio: { x: ponto.x + dx, y: ponto.y + dy },
      fim: ponto,
    };
  }
  if (tipo === FERRAMENTAS.CIRCULO) {
    return {
      tipo,
      cor,
      inicio: { x: ponto.x - lado, y: ponto.y - lado * 0.6 },
      fim: { x: ponto.x + lado, y: ponto.y + lado * 0.6 },
    };
  }
  return { tipo, cor, pontos: [ponto] };
};

// Meio da imagem, um passo ao lado a cada marca: duas formas seguidas pelo teclado não
// ficam uma em cima da outra.
export const pontoDoTeclado = (quantas, { largura, altura }) => {
  const passo = (quantas % 5) * 0.06;
  return { x: largura * (0.5 + passo), y: altura * (0.5 + passo) };
};

// Os dois jeitos de fazer o círculo: dar a volta no alvo (o fim do caminho fica perto do
// começo) ou arrastar de um canto ao outro.
const cantosDoCirculo = pontos => {
  const primeiro = pontos[0];
  const ultimo = pontos[pontos.length - 1];
  const xs = pontos.map(({ x }) => x);
  const ys = pontos.map(({ y }) => y);
  const menor = { x: Math.min(...xs), y: Math.min(...ys) };
  const maior = { x: Math.max(...xs), y: Math.max(...ys) };
  return distancia(primeiro, ultimo) < distancia(menor, maior) / 2
    ? { inicio: menor, fim: maior }
    : { inicio: primeiro, fim: ultimo };
};

const COMECO = {
  [FERRAMENTAS.CIRCULO]: ponto => ({
    inicio: ponto,
    fim: ponto,
    pontos: [ponto],
  }),
  [FERRAMENTAS.SETA]: ponto => ({ inicio: ponto, fim: ponto }),
  [FERRAMENTAS.CANETA]: ponto => ({ pontos: [ponto] }),
};

export const comecarMarca = ({ tipo, cor, ponto }) => ({
  tipo,
  cor,
  ...COMECO[tipo](ponto),
});

export const continuarMarca = (marca, ponto) => {
  if (marca.tipo === FERRAMENTAS.SETA) return { ...marca, fim: ponto };
  const pontos = [...marca.pontos, ponto];
  if (marca.tipo === FERRAMENTAS.CANETA) return { ...marca, pontos };
  return { ...marca, pontos, ...cantosDoCirculo(pontos) };
};

// Soltou sem arrastar: foi um toque.
export const foiSoUmToque = (marca, folga) => {
  const pontos = marca.pontos || [marca.inicio, marca.fim];
  return pontos.every(ponto => distancia(pontos[0], ponto) < folga);
};

const quebrarPalavra = (medir, palavra, larguraMaxima) => {
  const pedacos = [''];
  Array.from(palavra).forEach(letra => {
    const atual = pedacos[pedacos.length - 1];
    if (atual && medir(atual + letra) > larguraMaxima) pedacos.push(letra);
    else pedacos[pedacos.length - 1] = atual + letra;
  });
  return pedacos;
};

export const quebrarEmLinhas = (medir, texto, larguraMaxima) =>
  texto
    .split(' ')
    .flatMap(palavra => quebrarPalavra(medir, palavra, larguraMaxima))
    .reduce((linhas, pedaco) => {
      const atual = linhas[linhas.length - 1];
      if (atual === undefined) return [pedaco];
      const junto = `${atual} ${pedaco}`;
      if (medir(junto) > larguraMaxima) return [...linhas, pedaco];
      return [...linhas.slice(0, -1), junto];
    }, []);

// Onde cada linha do texto fica: centrado no ponto e sempre inteiro dentro da imagem.
export const disporTexto = (medir, { texto, ponto }, imagem) => {
  const { letra } = medidasDaMarca(imagem);
  const margem = letra * 0.4;
  const linhas = quebrarEmLinhas(medir, texto, imagem.largura - margem * 2);
  const entrelinha = letra * 1.2;
  const meiaLargura = Math.max(...linhas.map(medir)) / 2;
  const meiaAltura = (linhas.length * entrelinha) / 2;
  const x = limitar(
    ponto.x,
    meiaLargura + margem,
    Math.max(imagem.largura - meiaLargura - margem, meiaLargura + margem)
  );
  const y = limitar(
    ponto.y,
    meiaAltura + margem,
    Math.max(imagem.altura - meiaAltura - margem, meiaAltura + margem)
  );
  return linhas.map((linha, indice) => ({
    linha,
    x,
    y: y - meiaAltura + entrelinha * (indice + 0.5),
  }));
};

const caminhoDoCirculo = (contexto, { inicio, fim }) => {
  contexto.ellipse(
    (inicio.x + fim.x) / 2,
    (inicio.y + fim.y) / 2,
    Math.abs(fim.x - inicio.x) / 2,
    Math.abs(fim.y - inicio.y) / 2,
    0,
    0,
    Math.PI * 2
  );
};

const caminhoDaSeta = (contexto, { inicio, fim }, traco) => {
  const angulo = Math.atan2(fim.y - inicio.y, fim.x - inicio.x);
  const ponta = Math.min(traco * 5, distancia(inicio, fim) * 0.6);
  const asa = lado => ({
    x: fim.x - ponta * Math.cos(angulo + (lado * Math.PI) / 6),
    y: fim.y - ponta * Math.sin(angulo + (lado * Math.PI) / 6),
  });
  contexto.moveTo(inicio.x, inicio.y);
  contexto.lineTo(fim.x, fim.y);
  contexto.moveTo(asa(1).x, asa(1).y);
  contexto.lineTo(fim.x, fim.y);
  contexto.lineTo(asa(-1).x, asa(-1).y);
};

// Curva pelos meios: o risco feito com o dedo sai liso.
const caminhoDaCaneta = (contexto, { pontos }) => {
  const [primeiro, ...resto] = pontos;
  contexto.moveTo(primeiro.x, primeiro.y);
  if (!resto.length) contexto.lineTo(primeiro.x, primeiro.y);
  resto.forEach((ponto, indice) => {
    const proximo = resto[indice + 1] || ponto;
    contexto.quadraticCurveTo(
      ponto.x,
      ponto.y,
      (ponto.x + proximo.x) / 2,
      (ponto.y + proximo.y) / 2
    );
  });
};

const CAMINHOS = {
  [FERRAMENTAS.CIRCULO]: caminhoDoCirculo,
  [FERRAMENTAS.SETA]: caminhoDaSeta,
  [FERRAMENTAS.CANETA]: caminhoDaCaneta,
};

const desenharTexto = (contexto, marca, imagem) => {
  const { letra } = medidasDaMarca(imagem);
  contexto.font = `600 ${letra}px ${FONTE}`;
  contexto.textAlign = 'center';
  contexto.textBaseline = 'middle';
  const medir = texto => contexto.measureText(texto).width;
  const linhas = disporTexto(medir, marca, imagem);
  contexto.strokeStyle = marca.cor.contorno;
  contexto.lineWidth = letra * 0.2;
  linhas.forEach(({ linha, x, y }) => contexto.strokeText(linha, x, y));
  contexto.fillStyle = marca.cor.valor;
  linhas.forEach(({ linha, x, y }) => contexto.fillText(linha, x, y));
};

const desenharForma = (contexto, marca, imagem) => {
  const { traco } = medidasDaMarca(imagem);
  contexto.beginPath();
  CAMINHOS[marca.tipo](contexto, marca, traco);
  contexto.strokeStyle = marca.cor.contorno;
  contexto.lineWidth = traco * 1.6;
  contexto.stroke();
  contexto.strokeStyle = marca.cor.valor;
  contexto.lineWidth = traco;
  contexto.stroke();
};

// O contexto já chega na escala da imagem original.
export const desenharMarcas = (contexto, marcas, imagem) => {
  contexto.lineCap = 'round';
  contexto.lineJoin = 'round';
  marcas.forEach(marca => {
    if (marca.tipo === FERRAMENTAS.TEXTO) {
      desenharTexto(contexto, marca, imagem);
    } else {
      desenharForma(contexto, marca, imagem);
    }
  });
};
