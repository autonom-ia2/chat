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

export const ESCREVER_OPCAO = 'conversaCanal:escreverOpcao';

// { [conversa]: { mensagem, titulo, solta } }. `solta`: a assinatura já voltou; o título fica
// só para o toque seguinte trocar a opção em vez de somar outra.
const GUARDADAS = 'opcaoNaResposta';
const guardada = conversa => LocalStorage.getFromJsonStore(GUARDADAS, conversa);
const guardar = (conversa, opcao) =>
  LocalStorage.updateJsonStore(GUARDADAS, conversa, opcao);

const ehRespostaDe = (opcao, conversa, texto) =>
  Boolean(opcao) &&
  !opcao.solta &&
  (texto || '').includes(opcao.titulo) &&
  LocalStorage.getFromJsonStore(
    LOCAL_STORAGE_KEYS.MESSAGE_REPLY_TO,
    conversa
  ) === opcao.mensagem;

// A opção ainda está escrita e a citação da mensagem dela continua aberta: sem assinatura.
export const respondeComOpcao = (conversa, texto) =>
  ehRespostaDe(guardada(conversa), conversa, texto);

// O documento do editor para um texto que já estava na caixa (rascunho reaberto, gravador
// fechado). O editor lê o texto como markdown e, nesta caixa, "1. Vendas" voltaria "Vendas":
// a linha da opção entra como texto puro, e o resto é lido como sempre (`ler`).
export const documentoComOpcao = ({ conversa, texto, schema, ler }) => {
  if (!respondeComOpcao(conversa, texto)) return ler(texto);
  const { titulo } = guardada(conversa);
  const blocos = texto.split('\n\n');
  const indice = blocos.findIndex(bloco => bloco.includes(titulo));
  if (indice < 0) return ler(texto);

  const lidos = partes => {
    const trecho = partes.join('\n\n');
    return trecho.trim() ? ler(trecho).content.content : [];
  };
  return schema.node('doc', null, [
    ...lidos(blocos.slice(0, indice)),
    schema.node('paragraph', null, schema.text(blocos[indice].trim())),
    ...lidos(blocos.slice(indice + 1)),
  ]);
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

// Onde a opção entra: no lugar da anterior; no parágrafo vazio do cursor; ou numa linha nova
// depois do que a pessoa já escreveu.
const lugarDaOpcao = ({ doc, selection }, anterior) => {
  let lugar = null;
  doc.forEach((no, posicao) => {
    if (anterior && no.textContent === anterior)
      lugar = { de: posicao, ate: posicao + no.nodeSize };
  });
  if (lugar) return lugar;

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
  const { de, ate } = lugarDaOpcao(tr, guardada(conversa)?.titulo);
  const paragrafo = schema.nodes.paragraph.create(null, schema.text(titulo));
  tr.replaceWith(de, ate, paragrafo);
  guardar(conversa, { mensagem, titulo });
  // O cursor fica no fim da opção, para a pessoa continuar dali.
  return tr.setSelection(
    Selection.near(tr.doc.resolve(de + paragrafo.nodeSize - 1), -1)
  );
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

  if (!texto.includes(opcao.titulo))
    LocalStorage.deleteFromJsonStore(GUARDADAS, conversa);
  if (opcao.solta) return null;
  if (texto.includes(opcao.titulo))
    guardar(conversa, { ...opcao, solta: true });
  if (!assinatura || inicioDaAssinatura(state.doc, assinatura) !== null)
    return null;

  const { content } = new MessageMarkdownTransformer(state.schema).parse(
    appendSignature('', assinatura.texto, assinatura.canal)
  );
  return state.tr.insert(state.doc.content.size, content);
};
