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
      // O que o Guia disse antes de consultar: vale até a próxima fala (#4082).
      fala: '',
      // { total, ultimos }: o que já ficou pronto na conta neste pedido (#4082).
      feitos: null,
      // O que está na tela e o que esta rodada já escreveu. São iguais, menos
      // quando o Guia recomeça: o que a pessoa lia fica até o novo alcançar.
      texto: '',
      chegando: '',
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
    item.chegando = '';
  }
  return true;
};

const comEtapa = (item, { etapa, sobre }) => {
  item.etapa = etapa;
  item.sobre = sobre || null;
  item.chegando = '';
};

const comTexto = (item, texto) => {
  item.chegando = texto;
  if (texto.length >= item.texto.length) item.texto = texto;
};

// Só cresce: o aviso que chega fora de hora não apaga o que já ficou pronto.
const comFeitos = (item, feitos) => {
  if (feitos?.total > (item.feitos?.total || 0)) item.feitos = feitos;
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
  comFeitos(item, data.feitos);
  if (data.fala) item.fala = data.fala;
  if (data.etapa) {
    comEtapa(item, data);
    return;
  }
  if (!data.texto) return;
  if (data.de <= item.chegando.length) {
    const novo = item.chegando.slice(0, data.de) + data.texto;
    // Um pedaço que a busca já tinha trazido não encurta o que chegou.
    if (!item.chegando.startsWith(novo)) comTexto(item, novo);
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
  const mesma = rodada === item.rodada;
  naRodada(item, rodada);
  comFeitos(item, vindo.feitos);
  // A fala que já veio pelo cabo nesta rodada pode ser mais nova que a da busca.
  if (vindo.fala && !(mesma && item.peloCabo && item.fala)) {
    item.fala = vindo.fala;
  }
  if (vindo.texto) {
    if (vindo.texto.length > item.chegando.length) comTexto(item, vindo.texto);
  } else if (
    vindo.etapa &&
    (!mesma || !(item.chegando || (item.etapa && item.peloCabo)))
  ) {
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
    // Outra tela (a conversa embutida) esperava o mesmo pedido: ela para aqui.
    acordar(id);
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
