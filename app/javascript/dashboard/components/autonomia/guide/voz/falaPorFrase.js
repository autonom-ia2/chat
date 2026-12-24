// O texto do Guia enquanto ele é escrito, virando frases para a voz (#4086). Só sai frase completa, e nunca um link.
// O que já foi falado não se desdiz: se o texto final mudou o que ela ouviu, sai uma correção.
import MarkdownIt from 'markdown-it';

// Ao vivo saem as primeiras frases. O resto vai junto no fim, e a voz conta o principal: a resposta inteira está na tela.
export const FRASES_AO_VIVO = 3;
// "Sim.", "1." e "Dra." não valem uma fala: esperam a próxima.
const FRASE_CURTA = 15;
const LINK = 'link na tela';
const GRAFICO = '[grafico:';
const FIM_DE_LINHA = [
  'paragraph_close',
  'heading_close',
  'list_item_close',
  'tr_close',
];
// O que muda enquanto o Markdown se completa, sem mudar o que foi dito.
const SINAIS = ' \n\t*_`#|~>-,.:';
// Entre dois números, estes mudam o valor: "1.500" não é "15,00".
const DO_NUMERO = '.,:-';

const markdown = new MarkdownIt({ linkify: true });
markdown.linkify.set({ fuzzyEmail: false });

const trechoFalado = (token, doLink) => {
  if (token.type === 'softbreak' || token.type === 'hardbreak') return ' ';
  if (token.type !== 'text' && token.type !== 'code_inline') return '';
  if (doLink?.info === 'auto') return LINK;
  // `[https://…](https://…)`: o texto do link é o próprio endereço.
  return doLink && markdown.linkify.test(token.content) ? LINK : token.content;
};

const linhaFalada = tokens => {
  let link = null;
  return tokens
    .map(token => {
      if (token.type === 'link_open') link = token;
      if (token.type === 'link_close') link = null;
      return trechoFalado(token, link);
    })
    .join('');
};

const semGraficos = texto =>
  texto
    .split(GRAFICO)
    .map((parte, i) => (i ? parte.slice(parte.indexOf(']') + 1) : parte))
    .join('');

// O que a voz pode dizer de um texto em Markdown.
export const paraFalar = texto =>
  markdown
    .parse(semGraficos(texto || ''), {})
    .map(token => {
      if (token.type === 'inline') return linhaFalada(token.children);
      if (token.type === 'td_close' || token.type === 'th_close') return ', ';
      return FIM_DE_LINHA.includes(token.type) ? '\n' : '';
    })
    .join('')
    .trim();

const frasesDe = texto => {
  // Navegador antigo: a resposta sai inteira, no fim.
  if (!Intl.Segmenter) return texto ? [texto] : [];
  const partes = new Intl.Segmenter(undefined, { granularity: 'sentence' });
  const frases = [];
  let junto = '';
  [...partes.segment(texto)].forEach(({ segment }) => {
    junto += segment;
    if (junto.trim().length < FRASE_CURTA) return;
    frases.push(junto.trim());
    junto = '';
  });
  if (junto.trim()) frases.push(junto.trim());
  return frases;
};

// `[texto](endereço` pela metade espera fechar.
const semLinkAberto = texto => {
  const abre = texto.lastIndexOf('[');
  const fecha = texto.indexOf(']', abre);
  if (abre < 0) return texto;
  const inteiro =
    fecha > 0 &&
    fecha + 1 < texto.length &&
    (texto[fecha + 1] !== '(' || texto.indexOf(')', fecha) > 0);
  return inteiro ? texto : texto.slice(0, abre);
};

const ehNumero = letra => letra >= '0' && letra <= '9';
const essencia = texto =>
  [...texto]
    .filter(
      (letra, i, letras) =>
        !SINAIS.includes(letra) ||
        (DO_NUMERO.includes(letra) &&
          ehNumero(letras[i - 1]) &&
          ehNumero(letras[i + 1]))
    )
    .join('');

export const criarFalaPorFrase = () => {
  let dito = '';
  let quantas = 0;

  // As frases que ela ainda não ouviu, ou `null` quando o texto já não é o que foi falado.
  const novas = frases => {
    const inteiro = essencia(frases.join(' '));
    if (!inteiro.startsWith(dito)) return null;
    let lido = 0;
    return frases.filter(frase => {
      lido += essencia(frase).length;
      return lido > dito.length;
    });
  };

  return {
    comecou: () => quantas > 0,
    // O texto até aqui, sempre desde o começo. A última frase pode estar pela metade, e fica para depois.
    andar: texto => {
      const prontas = frasesDe(paraFalar(semLinkAberto(texto || ''))).slice(
        0,
        -1
      );
      const frases = (novas(prontas) || []).slice(0, FRASES_AO_VIVO - quantas);
      frases.forEach(frase => {
        dito += essencia(frase);
      });
      quantas += frases.length;
      return frases;
    },
    // O texto final. -> { resto } com o que falta dizer, ou { correcao }.
    terminar: texto => {
      const falado = paraFalar(texto);
      const resto = novas(frasesDe(falado));
      return resto ? { resto: resto.join(' ') } : { correcao: falado };
    },
  };
};
