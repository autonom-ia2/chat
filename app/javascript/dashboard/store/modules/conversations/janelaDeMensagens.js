import { bordasDaLacuna, jaGravada, veioDepois } from './mensagemAtualizada';

// Limite de ConversaCanal::MensagensPorData#entre (#3359). Resposta com esse tamanho pode ter sido cortada.
export const LIMITE_DO_INTERVALO = 1000;
// Na volta da conexão, confere só as últimas da memória. O número é baixo porque, quando o servidor reinicia, todas as abas
// abertas conferem ao mesmo tempo.
const CONFERIDAS_NA_VOLTA = 100;

const cortouNoFim = pagina =>
  pagina.length >= LIMITE_DO_INTERVALO ? pagina[pagina.length - 1].id : null;

// De onde conferir na volta da conexão. Com um trecho por buscar, só o que vem depois dele.
export const inicioDaConferencia = chat => {
  const depoisDoTrecho = chat.lacunaApos
    ? chat.messages.slice(bordasDaLacuna(chat).posicao + 1)
    : chat.messages;
  const gravadas = depoisDoTrecho.filter(jaGravada);
  return gravadas.at(-CONFERIDAS_NA_VOLTA) ?? gravadas[0];
};

// A provisória fica pela data, e nunca se perde: pode ser um envio que falhou.
const comAsProvisorias = (gravadas, provisorias) => {
  const lista = [...gravadas];
  provisorias.forEach(provisoria => {
    const posicao = lista.findIndex(
      item => jaGravada(item) && item.created_at > provisoria.created_at
    );
    lista.splice(posicao === -1 ? lista.length : posicao, 0, provisoria);
  });
  return lista;
};

// Troca o que está na memória pela página da API. Ficam: a que chegou depois da página, a que ainda não foi gravada e, com
// `aPartirDe`, tudo o que vem antes dessa mensagem.
// - `intervalo`: a página começa na mensagem do link, e o servidor pode tê-la cortado. O trecho que falta fica em
//   `lacunaApos`, o número da última mensagem antes dele.
// - `noPedido`: as mensagens da memória quando a busca começou. A que mudou ou chegou depois disso é mais nova que a página.
export const trocarJanela = (
  chat,
  pagina,
  { aPartirDe, intervalo = false, noPedido } = {}
) => {
  const naMemoria = new Map(chat.messages.map(item => [item.id, item]));
  const daPagina = new Set(pagina.map(({ id }) => id));
  const ultima = pagina[pagina.length - 1];
  const corte = aPartirDe
    ? chat.messages.findIndex(({ id }) => id === aPartirDe)
    : 0;
  const cabe = item => jaGravada(item) && !daPagina.has(item.id);
  const antes = chat.messages.slice(0, corte).filter(cabe);
  const ultimaDoPedido = noPedido
    ? chat.messages.findLastIndex(({ id }) => noPedido.has(id))
    : chat.messages.length;
  // A API ordena pela fração de segundo, que a tela não tem: a do mesmo segundo da última da página fica.
  const depois = chat.messages.filter(
    (item, posicao) =>
      posicao >= corte &&
      cabe(item) &&
      (posicao > ultimaDoPedido ||
        !ultima ||
        item.created_at >= ultima.created_at)
  );
  const atual = item => {
    const daMemoria = naMemoria.get(item.id);
    const mudou = daMemoria && noPedido?.get(item.id) !== daMemoria;
    return mudou ? daMemoria : item;
  };

  chat.messages = comAsProvisorias(
    [...antes, ...pagina.map(atual), ...depois],
    chat.messages.filter(item => !jaGravada(item))
  );
  if (intervalo) {
    chat.lacunaApos = cortouNoFim(pagina);
  } else if (!antes.some(({ id }) => id === chat.lacunaApos)) {
    chat.lacunaApos = null;
  }
};

// A página vai da última antes do trecho, inclusive, até a primeira depois dele.
export const preencherLacuna = (chat, pagina) => {
  const naMemoria = new Set(chat.messages.map(({ id }) => id));
  chat.messages.splice(
    bordasDaLacuna(chat).posicao + 1,
    0,
    ...pagina.filter(({ id }) => !naMemoria.has(id))
  );
  chat.lacunaApos = cortouNoFim(pagina);
};

// Troca no lugar a mensagem que já está na lista. A enviada que acabou de ser gravada pode estar também como provisória, se
// uma releitura a trouxe antes da resposta do envio, e vai para antes da primeira posterior a ela: a que falhou e foi reenviada
// estava no lugar da primeira tentativa, e a rolagem partiria dela.
export const trocarNoLugar = (chat, posicao, message) => {
  // O segundo aviso da enviada já não acha a provisória: o lugar dela está certo.
  const haProvisoria =
    message.echo_id && chat.messages.some(({ id }) => id === message.echo_id);
  if (!haProvisoria || !jaGravada(message)) {
    chat.messages[posicao] = message;
    return;
  }
  const eDela = ({ id }) => id === message.id || id === message.echo_id;
  const antes = chat.messages.slice(0, posicao).filter(item => !eDela(item));
  const outras = chat.messages.filter(item => !eDela(item));
  const posterior = outras.findIndex(
    item => jaGravada(item) && veioDepois(item, message)
  );
  const lugar =
    posterior === -1 ? outras.findLastIndex(jaGravada) + 1 : posterior;
  outras.splice(Math.max(antes.length, lugar), 0, message);
  chat.messages = outras;
};
