import { recursoDaAcao, recursoEhDe } from '../contaMudou';

// A ação do cartão é só uma mensagem para um cliente (#4086)? Então o cartão mostra a mensagem, e não a lista de campos.
// Anexo, modelo ou nota interna mostram tudo, como no painel. -> { conversaId, texto } ou null.
const SO_TEXTO = ['content', 'message_type', 'private'];

export const textoParaCliente = ({ nome, dados }) => {
  if (!nome.endsWith('conversations/:conversation_id/messages')) return null;
  const { caminho = {}, corpo = {} } = dados || {};
  const campos = Object.keys(corpo).filter(campo => corpo[campo] !== null);
  if (corpo.private || !corpo.content) return null;
  if (campos.some(campo => !SO_TEXTO.includes(campo))) return null;
  return { conversaId: caminho.conversation_id, texto: corpo.content };
};

// A campanha confirma no Guia escrito, com espaço para tudo o que ela precisa ler, e não no cartão da barra.
const CAMPANHAS = [
  'campaigns',
  'whatsapp_api_campaigns',
  'email_campaigns',
  'campaign_journey',
  'campaign_imports',
];

export const confirmaNoPainel = ({ nome }) =>
  CAMPANHAS.some(familia => recursoEhDe(recursoDaAcao(nome), familia));

// Na fila de ações (#4085), há outra para responder depois desta.
export const temProxima = ({ acao }) => acao.fila?.posicao < acao.fila?.total;

// As que vieram antes desta na mesma fila, da mais perto para a mais longe.
export const anterioresDaFila = (messages, { id, acao }) => {
  let falta = (acao.fila?.posicao || 1) - 1;
  const antes = [];
  messages
    .filter(outra => outra.id < id && outra.acao)
    .reverse()
    .forEach(outra => {
      if (!falta || outra.acao.fila?.posicao !== falta) return;
      antes.push(outra);
      falta -= 1;
    });
  return antes;
};

// #4085 — faltando algo na campanha, o cartão leva ao conserto. Depois que a pessoa responde, ele já não tem o que
// decidir: quem decide é o próximo cartão. Um aviso do Guia no meio não conta como resposta, nem o que ela escreveu
// antes de o cartão aparecer (o da fila pode entrar no meio da conversa).
//
// Reaberta a conversa, o cartão da fila volta para junto do primeiro, e a ordem não diz mais o que veio antes dele: vale
// o toque no conserto ou a mesma ação proposta de novo. Quem diz qual é a campanha é o registro; a nova, sem ele, é o nome.
// O mesmo na hora marcada que passou: o que a pessoa escreveu entre o cartão e o toque não responde à pergunta nova.
const qualAcao = ({ nome, dados }) => {
  const corpo = dados?.corpo || {};
  const titulo = (corpo.campaign || corpo).title;
  return `${nome} ${dados?.caminho?.id ?? titulo}`;
};

// #4085 — o toque foi num cartão cujo pedido mudou: onde está o que vale, igual na tela e na voz.
export const fraseDeQueMudou = ({ acao: { mudou } }) => {
  if (!mudou) return 'GUIA_VOZ.MUDOU';
  if (mudou.conversa_id) return 'AUTONOMIA_GUIDE.ACTION.MOVED';
  return mudou.onde_ver
    ? 'AUTONOMIA_GUIDE.ACTION.MOVED_DONE'
    : 'AUTONOMIA_GUIDE.ACTION.MOVED_GONE';
};

const emLista = publico => {
  if (typeof publico !== 'string') return publico;
  try {
    return JSON.parse(publico);
  } catch {
    return null;
  }
};

// As etiquetas, ou a lista importada, da campanha. Sem conhecer todas, não dá para comparar.
const publicoDe = ({ dados }) => {
  const corpo = dados?.corpo || {};
  if (corpo.campaign_import_id)
    return { tipo: 'lista', ids: [String(corpo.campaign_import_id)] };

  const itens = emLista((corpo.campaign || corpo).audience);
  const conhecidas =
    Array.isArray(itens) &&
    itens.length > 0 &&
    itens.every(item => item?.type === 'Label' && item.id);
  return conhecidas
    ? { tipo: 'etiqueta', ids: itens.map(({ id }) => String(id)) }
    : null;
};

// O mesmo nome para outras pessoas é outra campanha: ela pediu as duas. A que já existe é uma só, com qualquer público.
// A mesma regra do servidor (`TrocaNaFila#outra_campanha?`).
const paraOutros = (uma, outra) => {
  const [de, para] = [publicoDe(uma), publicoDe(outra)];
  return (
    !uma.dados?.caminho?.id &&
    de !== null &&
    de.tipo === para?.tipo &&
    !de.ids.some(id => para.ids.includes(id))
  );
};

// A corrigida ainda pede algo, e a que esperava na fila veio antes dela (#4212): a resposta fala de uma campanha, e o cartão
// é de outra.
export const passouNaFrente = (messages, { acao }) => {
  const antigas = messages.filter(({ pedidoId }) =>
    acao.no_lugar_de?.includes(pedidoId)
  );
  return (
    antigas.length > 0 &&
    antigas.every(
      antiga =>
        qualAcao(antiga.acao) !== qualAcao(acao) ||
        paraOutros(antiga.acao, acao)
    )
  );
};

// O que os botões do conserto escrevem na conversa: a pergunta, ou cada escolha à vista.
const pedidosDo = conserto => [
  conserto.pedido,
  ...(conserto.opcoes || []).map(({ pedido }) => pedido),
];

// Os botões que estão na tela, para a voz dizer o nome deles. O texto que os recebe já traz as aspas de fora.
export const botoesDoConserto = ({ opcoes, rotulo }) =>
  opcoes?.map(opcao => opcao.rotulo).join('", "') || rotulo;

export const consertoRespondido = (messages, { id, acao, chegouEm }) => {
  const conserto = acao?.descricao?.conserto;
  if (!conserto) return false;

  const pedidos = pedidosDo(conserto);
  const depois = messages.filter(outra => outra.id > id);
  if (conserto.agora || (acao.fila?.posicao > 1 && !chegouEm))
    return depois.some(
      outra =>
        pedidos.includes(outra.message.content) ||
        (outra.acao &&
          qualAcao(outra.acao) === qualAcao(acao) &&
          !(conserto.agora && paraOutros(acao, outra.acao)))
    );
  // O botão de outro cartão abre o assunto do outro, e o que ela escreve depois pode ser sobre ele: daí em diante, só o
  // toque neste conserto ou a mesma ação proposta de novo respondem a este. Pela voz, a pergunta do botão entra depois que
  // este já apareceu.
  const deOutroCartao = messages
    .filter(outra => outra.id !== id && outra.acao?.descricao?.conserto)
    .flatMap(outra => pedidosDo(outra.acao.descricao.conserto));
  // Por escrito, a pergunta do botão entra antes: é ela que tira o outro cartão do caminho e faz este aparecer.
  const antes = messages
    .filter(outra => outra.id < id)
    .reduce((a, b) => (b.id > a.id ? b : a), { id: 0 });
  let outroAssunto =
    Boolean(chegouEm) &&
    antes.message_type === 'user' &&
    deOutroCartao.includes(antes.message.content);
  return depois.some(outra => {
    const { message_type: quem, message, acao: nova } = outra;
    if (pedidos.includes(message.content)) return true;
    if (quem !== 'user')
      return outroAssunto && Boolean(nova) && qualAcao(nova) === qualAcao(acao);
    if (deOutroCartao.includes(message.content)) outroAssunto = true;
    return !outroAssunto;
  });
};
