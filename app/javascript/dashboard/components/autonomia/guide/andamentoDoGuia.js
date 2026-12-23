import { reactive } from 'vue';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';

// #4083 — o que o Guia está fazendo e já escreveu em cada pedido, enquanto ele
// trabalha. Chega pelo cabo do painel (`guide.pedido.andamento`,
// `Autonomia::Guide::AoVivo`); sem cabo, a busca da resposta traz o mesmo.
//
// O aviso pode chegar antes de a tela saber o número do pedido: por isso tudo o
// que chega fica guardado por pedido, só dos últimos.
//
// O texto é provisório. Quem manda é a resposta final, que vem pela busca.
const MAX_PEDIDOS = 8;

const pedidos = reactive(new Map());
const esperas = new Map();
let ouvindo = false;

const abrir = id => {
  if (!pedidos.has(id)) {
    pedidos.set(id, {
      rodada: 0,
      etapa: null,
      sobre: null,
      texto: '',
      // Rodada nova: o texto que está na tela fica até o novo começar.
      recomecou: false,
      peloCabo: false,
      fim: false,
    });
    if (pedidos.size > MAX_PEDIDOS) pedidos.delete(pedidos.keys().next().value);
  }
  return pedidos.get(id);
};

const acordar = id => {
  esperas.get(id)?.();
  esperas.delete(id);
};

// `false` quando o aviso é de uma rodada que já passou.
const naRodada = (item, rodada) => {
  if (rodada < item.rodada) return false;
  if (rodada > item.rodada) {
    item.rodada = rodada;
    item.recomecou = true;
  }
  return true;
};

const comEtapa = (item, { etapa, sobre }) => {
  item.etapa = etapa;
  item.sobre = sobre || null;
  item.texto = '';
};

const comTexto = (item, texto) => {
  item.texto = texto;
  item.recomecou = false;
};

const receber = data => {
  if (!data?.pedido_id) return;
  const item = abrir(data.pedido_id);
  if (data.fim) {
    item.fim = true;
    acordar(data.pedido_id);
    return;
  }
  item.peloCabo = true;
  if (!naRodada(item, data.rodada)) return;
  if (data.etapa) {
    comEtapa(item, data);
    return;
  }
  if (!data.texto) return;
  const atual = item.recomecou ? '' : item.texto;
  if (data.de <= atual.length) {
    const novo = atual.slice(0, data.de) + data.texto;
    // Um pedaço que a busca já tinha trazido não encurta o que está na tela.
    if (!atual || !atual.startsWith(novo)) comTexto(item, novo);
  } else {
    // Faltou um pedaço (o cabo caiu e voltou): a busca traz o texto inteiro.
    item.peloCabo = false;
  }
};

// O cabo caiu: volta a valer a busca, no ritmo dela.
const semCabo = () =>
  pedidos.forEach(item => {
    item.peloCabo = false;
  });

// O andamento que veio na busca. Só entra se estiver à frente do que a tela tem.
export const andamentoDaBusca = (id, data) => {
  const vindo = data?.andamento || (data?.etapa ? { etapa: data.etapa } : null);
  if (!vindo) return;
  const item = abrir(id);
  const rodada = vindo.rodada || 0;
  if (rodada < item.rodada) return;
  const mesma = rodada === item.rodada && !item.recomecou;
  naRodada(item, rodada);
  if (vindo.texto) {
    if (!mesma || vindo.texto.length > item.texto.length)
      comTexto(item, vindo.texto);
  } else if (!mesma || !(item.texto || item.peloCabo)) {
    comEtapa(item, vindo);
  }
};

export const esquecerAndamento = id => {
  pedidos.delete(id);
  acordar(id);
};

export const andamentoDoPedido = id => (id ? pedidos.get(id) : null) || null;

// Espera a hora da próxima busca. O fim do pedido, avisado pelo cabo, encurta a
// espera; com o cabo trazendo tudo, a busca é só garantia e pode ser mais rara.
export const esperarBusca = (id, { semAviso, comAviso }) =>
  new Promise(resolve => {
    const item = abrir(id);
    if (item.fim) {
      item.fim = false;
      resolve();
      return;
    }
    const relogio = setTimeout(
      () => acordar(id),
      item.peloCabo ? comAviso : semAviso
    );
    esperas.set(id, () => {
      clearTimeout(relogio);
      item.fim = false;
      resolve();
    });
  });

export const ouvirAndamento = () => {
  if (ouvindo) return;
  ouvindo = true;
  emitter.on(BUS_EVENTS.GUIDE_PEDIDO_ANDAMENTO, receber);
  emitter.on(BUS_EVENTS.WEBSOCKET_DISCONNECT, semCabo);
};
