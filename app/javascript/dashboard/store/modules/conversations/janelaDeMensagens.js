import { bordasDaLacuna, jaGravada, veioDepois } from './mensagemAtualizada';

// Limites do servidor (#3359). Resposta com esse tamanho pode ter sido cortada.
export const LIMITE_DEPOIS_DA_MARCA = 100; // MessageFinder#messages_after
const LIMITE_DO_INTERVALO = 1000; // ConversaCanal::MensagensPorData#entre

const cortouNoFim = pagina =>
  pagina.length >= LIMITE_DO_INTERVALO ? pagina[pagina.length - 1].id : null;

// Troca o que está na memória pela página da API, mais o que veio depois dela: a nova que chegou enquanto a API respondia
// e a que ainda está sendo enviada. `intervalo`: a página começa na mensagem do link, e o servidor pode tê-la cortado.
// O trecho que falta fica em `lacunaApos`: o número da última mensagem antes dele.
export const trocarJanela = (chat, pagina, { intervalo = false } = {}) => {
  const ultima = pagina[pagina.length - 1];
  const daPagina = new Set(pagina.map(({ id }) => id));
  const depois = chat.messages.filter(
    item =>
      !daPagina.has(item.id) &&
      (!ultima || !jaGravada(item) || veioDepois(item, ultima))
  );
  chat.messages = [...pagina, ...depois];
  chat.lacunaApos = intervalo ? cortouNoFim(pagina) : null;
};

// A página vai da última antes da lacuna, inclusive, até a primeira depois dela.
export const preencherLacuna = (chat, pagina) => {
  const naMemoria = new Set(chat.messages.map(({ id }) => id));
  chat.messages.splice(
    bordasDaLacuna(chat).posicao + 1,
    0,
    ...pagina.filter(({ id }) => !naMemoria.has(id))
  );
  chat.lacunaApos = cortouNoFim(pagina);
};

// A marca de uma queda anterior não vale para a conversa que foi relida depois dela.
export const marcaNaMemoria = (chat, marca) =>
  Boolean(marca) && chat.messages.some(({ id }) => id === marca);

// De onde buscar na volta da conexão: o maior número da memória quando ela caiu. O que foi gravado na queda tem número
// maior. A marca anterior que ainda está na memória continua valendo: a sincronização dela não terminou.
export const marcaDaQueda = (chat, marcaAnterior) => {
  if (marcaNaMemoria(chat, marcaAnterior)) return marcaAnterior;
  const gravadas = chat.messages.filter(jaGravada).map(({ id }) => id);
  return gravadas.length ? Math.max(...gravadas) : null;
};
