import { bordasDaLacuna, jaGravada } from './mensagemAtualizada';

// Limite de ConversaCanal::MensagensPorData#entre (#3359). Resposta com esse tamanho pode ter sido cortada.
export const LIMITE_DO_INTERVALO = 1000;
// Na volta da conexão, confere só as últimas da memória: sobra espaço no intervalo para as que chegaram na queda.
const CONFERIDAS_NA_VOLTA = 500;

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
// - `noPedido`: as mensagens da memória quando a busca começou. A que mudou depois disso é mais nova que a da página.
export const trocarJanela = (
  chat,
  pagina,
  { aPartirDe, intervalo = false, noPedido = new Set() } = {}
) => {
  const naMemoria = new Map(chat.messages.map(item => [item.id, item]));
  const daPagina = new Set(pagina.map(({ id }) => id));
  const ultima = pagina[pagina.length - 1];
  const corte = aPartirDe
    ? chat.messages.findIndex(({ id }) => id === aPartirDe)
    : 0;
  const cabe = item => jaGravada(item) && !daPagina.has(item.id);
  const antes = chat.messages.slice(0, corte).filter(cabe);
  // A API ordena pela fração de segundo, que a tela não tem: a do mesmo segundo da última da página fica.
  const depois = chat.messages
    .slice(corte)
    .filter(
      item => cabe(item) && (!ultima || item.created_at >= ultima.created_at)
    );
  const atual = item => {
    const daMemoria = naMemoria.get(item.id);
    return daMemoria && !noPedido.has(daMemoria) ? daMemoria : item;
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
