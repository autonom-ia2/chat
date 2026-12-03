// #3327: a opção tocada (lista ou botões que chegaram) na caixa de resposta.
// - Entra como texto puro, igual ao título: "1. Vendas" não vira item de lista e "*Vendas*"
//   não vira itálico, porque quem recebe pode comparar letra por letra.
// - Sai sem assinatura, mesmo com ela ligada (Rodrigo, 03/12/2026), pelo mesmo motivo. A
//   preferência não muda: a assinatura volta quando a citação fecha, quando a opção é apagada
//   e na mensagem seguinte.
// A opção escrita fica guardada por conversa, ao lado da citação, e sobrevive ao rascunho.
import {
  MessageMarkdownSerializer,
  MessageMarkdownTransformer,
  Selection,
} from '@chatwoot/prosemirror-schema';
import { LOCAL_STORAGE_KEYS } from 'dashboard/constants/localStorage';
import {
  appendSignature,
  removeSignature,
} from 'dashboard/helper/editorHelper';
import { LocalStorage } from 'shared/helpers/localStorage';
import { emitter } from 'shared/helpers/mitt';

export const ESCREVER_OPCAO = 'conversaCanal:escreverOpcao';

// { [conversa]: { mensagem, titulo, solta } }. `solta`: a assinatura já voltou; o título fica
// só para o toque seguinte trocar a opção em vez de somar outra.
const GUARDADAS = 'opcaoNaResposta';
const guardada = conversa => LocalStorage.getFromJsonStore(GUARDADAS, conversa);
const guardar = (conversa, opcao) =>
  LocalStorage.updateJsonStore(GUARDADAS, conversa, opcao);

const citacaoAberta = ({ mensagem }, conversa) =>
  LocalStorage.getFromJsonStore(
    LOCAL_STORAGE_KEYS.MESSAGE_REPLY_TO,
    conversa
  ) === mensagem;

// O toque fica guardado até o campo escrever: com o gravador aberto, o campo não está na tela.
let porEscrever = null;
export const escreverOpcao = opcao => {
  porEscrever = opcao;
  emitter.emit(ESCREVER_OPCAO);
};
// A opção que espera o campo desta conversa, uma vez só; null se a citação dela já fechou.
export const opcaoPorEscrever = conversa => {
  if (porEscrever?.conversa !== conversa) return null;
  const opcao = porEscrever;
  porEscrever = null;
  return citacaoAberta(opcao, conversa) ? opcao : null;
};

// Letra ou número logo depois do título é outra palavra: a opção "1" não é o "10h".
const continuaPalavra = letra =>
  Boolean(letra) &&
  (letra.toLowerCase() !== letra.toUpperCase() ||
    (letra >= '0' && letra <= '9'));

// Onde a opção está no texto, ou -1. Vale só no começo de um parágrafo: primeiro o parágrafo
// igual ao título; se não houver, o que começa com ele ("Manter, por favor").
const inicioDaOpcao = (texto, titulo) => {
  let comeco = -1;
  let posicao = texto.indexOf(titulo);
  while (posicao >= 0) {
    const resto = texto.slice(posicao + titulo.length);
    if (posicao === 0 || texto.slice(0, posicao).endsWith('\n\n')) {
      if (!resto || resto.startsWith('\n')) return posicao;
      if (comeco < 0 && !continuaPalavra(resto[0])) comeco = posicao;
    }
    posicao = texto.indexOf(titulo, posicao + 1);
  }
  return comeco;
};
const temOpcao = (texto, titulo) => inicioDaOpcao(texto || '', titulo) >= 0;

const ehRespostaDe = (opcao, conversa, texto) =>
  Boolean(opcao) &&
  !opcao.solta &&
  temOpcao(texto, opcao.titulo) &&
  citacaoAberta(opcao, conversa);

// A opção ainda está escrita e a citação da mensagem dela continua aberta: sem assinatura.
export const respondeComOpcao = (conversa, texto) =>
  ehRespostaDe(guardada(conversa), conversa, texto);

// O documento do editor para um texto que já estava na caixa (rascunho reaberto, gravador
// fechado). O editor lê o texto como markdown e, nesta caixa, "1. Vendas" voltaria "Vendas":
// a linha da opção entra como texto puro, e o resto é lido como sempre (`ler`).
export const documentoComOpcao = ({ conversa, texto, schema, ler }) => {
  if (!respondeComOpcao(conversa, texto)) return ler(texto);
  const { titulo } = guardada(conversa);
  const inicio = inicioDaOpcao(texto, titulo);
  const quebra = texto.indexOf('\n', inicio + titulo.length);
  const fim = quebra < 0 ? texto.length : quebra;
  const linha = texto.slice(inicio, fim);
  const depois = texto.slice(fim);

  const lidos = trecho => (trecho.trim() ? ler(trecho).content.content : []);
  const paragrafo = conteudo => schema.node('paragraph', null, conteudo);
  const montar = daOpcao =>
    schema.node('doc', null, [...lidos(texto.slice(0, inicio)), ...daOpcao]);

  // Shift+Enter depois da opção: o markdown marca a quebra com uma barra no fim da linha, e o
  // que vem depois continua no mesmo parágrafo.
  const [seguinte, ...outros] = lidos(depois);
  if (!depois.startsWith('\n\n') && linha.endsWith('\\')) {
    const continua = seguinte?.type === schema.nodes.paragraph;
    return montar([
      paragrafo([
        schema.text(linha.slice(0, -1)),
        schema.node('hard_break'),
        ...(continua ? seguinte.content.content : []),
      ]),
      ...(continua || !seguinte ? [] : [seguinte]),
      ...outros,
    ]);
  }
  return montar([paragrafo(schema.text(linha)), ...lidos(depois)]);
};

const textoDoNo = no => MessageMarkdownSerializer.serialize(no);

// Onde começa a assinatura no fim do documento (com o "--"), ou null. Pelos nós, sem ler o
// texto de novo: ler de novo transformaria "1. Vendas" em lista.
const inicioDaAssinatura = (doc, { texto, canal }) => {
  let inicio = null;
  doc.forEach((_, posicao) => {
    if (inicio !== null) return;
    const fim = textoDoNo(doc.cut(posicao));
    const resto = removeSignature(fim, texto, canal);
    if (resto !== fim && !resto.trim()) inicio = posicao;
  });
  return inicio;
};

const tirarAssinatura = (tr, assinatura) => {
  const inicio = inicioDaAssinatura(tr.doc, assinatura);
  if (inicio === null) return;
  const { paragraph } = tr.doc.type.schema.nodes;
  // O documento não fica vazio: sem nada antes da assinatura, sobra um parágrafo.
  tr.replaceWith(
    inicio,
    tr.doc.content.size,
    inicio === 0 ? paragraph.create() : []
  );
};

// Onde está a opção anterior, para o toque seguinte trocar só ela: "Manter, por favor" vira
// "Mudar o dia, por favor". Primeiro o parágrafo igual; se não houver, o que começa com ela.
const lugarDaAnterior = (doc, anterior) => {
  if (!anterior) return null;
  const achados = [];
  doc.forEach((no, posicao) => {
    const texto = no.isTextblock
      ? no.textBetween(0, no.content.size, '\n', '\n')
      : '';
    if (inicioDaOpcao(texto, anterior) === 0)
      achados.push({ igual: texto === anterior, de: posicao + 1 });
  });
  const lugar = achados.find(({ igual }) => igual) ?? achados[0];
  return lugar ? { de: lugar.de, ate: lugar.de + anterior.length } : null;
};

// Sem opção anterior: no parágrafo vazio do cursor ou numa linha nova depois do que a pessoa
// já escreveu.
const lugarNovo = ({ doc, selection }) => {
  const { $from } = selection;
  const de = $from.depth ? $from.before(1) : 0;
  const bloco = doc.nodeAt(de);
  const ate = de + (bloco?.nodeSize ?? 0);
  return bloco?.textContent ? { de: ate, ate } : { de, ate };
};

// assinatura: { texto, canal } quando ela está ligada nesta caixa; senão null.
export const transacaoDaOpcao = (
  state,
  { conversa, mensagem, titulo, assinatura }
) => {
  const { tr, schema } = state;
  if (assinatura) tirarAssinatura(tr, assinatura);
  const texto = schema.text(titulo);
  const anterior = lugarDaAnterior(tr.doc, guardada(conversa)?.titulo);
  const { de, ate } = anterior ?? lugarNovo(tr);
  tr.replaceWith(
    de,
    ate,
    anterior ? texto : schema.nodes.paragraph.create(null, texto)
  );
  guardar(conversa, { mensagem, titulo });
  // O cursor fica no fim da opção, para a pessoa continuar dali.
  const fim = de + titulo.length + (anterior ? 0 : 1);
  return tr.setSelection(Selection.near(tr.doc.resolve(fim), -1));
};

// Chamada quando o texto ou a citação muda. Devolve a transação que traz a assinatura de
// volta, ou null quando não há o que fazer.
export const transacaoDaAssinaturaDeVolta = (
  state,
  { conversa, assinatura }
) => {
  const opcao = guardada(conversa);
  if (!opcao) return null;
  const texto = textoDoNo(state.doc);
  if (ehRespostaDe(opcao, conversa, texto)) return null;

  if (!temOpcao(texto, opcao.titulo))
    LocalStorage.deleteFromJsonStore(GUARDADAS, conversa);
  if (opcao.solta) return null;
  if (temOpcao(texto, opcao.titulo))
    guardar(conversa, { ...opcao, solta: true });
  if (!assinatura || inicioDaAssinatura(state.doc, assinatura) !== null)
    return null;

  const { content } = new MessageMarkdownTransformer(state.schema).parse(
    appendSignature('', assinatura.texto, assinatura.canal)
  );
  return state.tr.insert(state.doc.content.size, content);
};
