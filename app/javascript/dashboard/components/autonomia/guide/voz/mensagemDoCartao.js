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
