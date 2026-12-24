import { ESPERAM_O_MATERIAL } from './redes';
import { NO_COMENTARIO, trava } from './quemResponde';

// Cuidar dos comentários (#4059): tudo o que espera a dona do post, numa fila só. Cada linha é uma pessoa ou um grupo que um toque
// resolve, e diz o que aconteceu (`tipo`, o texto em FILA.TITULO e FILA.MOTIVO) e o que o botão faz (`acao`). A primeira vai para o alto.
// O que não pede resposta agora fica em "Outros comentários". Quem diz se o comentário espera é o servidor (`waiting`), a mesma conta do
// cartão em Seus posts.

// Quanto o agente tem para ler os comentários de antes de ligar. Passou disso, o que ele não leu volta para a fila, um por um.
const ESPERA_DO_AGENTE_MS = 10 * 60 * 1000;

const PERGUNTARAM = ['no_private', 'kept', 'no_permission'];
const PASSOU_DO_PRAZO = ['expired', 'material_older', 'material'];
const ORDEM = [
  'QUER_COMPRAR',
  'PERGUNTOU_PRECO',
  'RECLAMOU',
  'SEM_RESPOSTA_NO_DIRECT',
  'MANDAR_TODOS',
  'DE_NOVO',
  'LIGAR',
  'LIGAR_FILA',
  'NAO_RECEBEU',
  'NAO_DEIXOU',
  'PRAZO',
  'NAO_SEI',
  'PERGUNTOU',
  'PROXIMO',
  'SEM_RESPOSTA',
  'ANTES',
];

const doTipo = (painel, kind) =>
  (painel?.to_see || []).filter(item => item.kind === kind);

// Quantos comentários de antes de ligar o agente está lendo agora.
export const lendoAgora = painel => {
  if (painel?.status !== 'ready' || painel.care !== 'on' || !painel.read_old)
    return 0;
  const desde = Date.parse(painel.read_old_at);
  return Date.now() - desde < ESPERA_DO_AGENTE_MS
    ? doTipo(painel, 'waiting').length
    : 0;
};

// O agente que responde, quando é o mesmo em todas as redes; senão, vazio, e a tela diz "o agente".
export const nomeDoAgente = painel => {
  const agentes = (painel?.responders || []).map(rede => rede.agente);
  const [primeiro] = agentes;
  return primeiro && agentes.every(agente => agente?.id === primeiro.id)
    ? primeiro.name
    : '';
};

// A rede em que ninguém responde os comentários, ou undefined.
export const redeParada = painel =>
  (painel?.responders || []).find(rede =>
    trava(rede, painel.modes?.includes(NO_COMENTARIO))
  );

const linhaDaPessoa = (item, noEnvioDeTodos) => {
  const { kind } = item;
  const falta =
    ESPERAM_O_MATERIAL.includes(kind) || (kind === 'failed' && item.can_retry);
  if (falta && item.can_send_private)
    return {
      tipo: 'NAO_RECEBEU',
      acao: 'mandar',
      dica: noEnvioDeTodos && item.close_person ? 'PROXIMO' : null,
    };
  if (kind === 'complaint') return { tipo: 'RECLAMOU' };
  if (kind === 'failed') return { tipo: 'NAO_DEIXOU', dica: 'PECA' };
  if (kind === 'material_paused') return { tipo: 'NAO_RECEBEU' };
  if (PASSOU_DO_PRAZO.includes(kind) || ESPERAM_O_MATERIAL.includes(kind))
    return { tipo: 'PRAZO', dica: 'PECA' };
  if (kind === 'unsure')
    return item.conversation_path
      ? { tipo: 'NAO_SEI', acao: 'abrir', dica: 'CONFIRA' }
      : { tipo: 'NAO_SEI', dica: 'PERGUNTE' };
  if (PERGUNTARAM.includes(kind)) return { tipo: 'PERGUNTOU' };
  if (kind === 'close_person') return { tipo: 'PROXIMO' };
  return { tipo: 'SEM_RESPOSTA' };
};

// #4010: quem espera no Direct por causa da venda (`sale.waiting`). Com o WhatsApp dela, o caminho é por lá.
const DA_VENDA = {
  wants: 'QUER_COMPRAR',
  price: 'PERGUNTOU_PRECO',
  no_answer: 'SEM_RESPOSTA_NO_DIRECT',
};
export const noDirect = id => `direct-${id}`;
// O que ela disse, e não a conversa inteira: a fala nova espera de novo.
export const falaNoDirect = ({ id, at }) => `${noDirect(id)}@${at}`;
const linhaDaVenda = pessoa => ({
  id: noDirect(pessoa.id),
  tipo: DA_VENDA[pessoa.kind],
  acao: pessoa.phone ? 'chamar' : 'responder-no-direct',
  pessoa,
});

const grupo = (tipo, acao, itens) => ({ id: tipo, tipo, acao, itens });

// `agenteLe`: o agente pode ler os comentários de antes de ligar (ligado, respondendo, e a rede deixa); senão, eles entram um por um.
// `indo`: os comentários com a mensagem a caminho, que já saíram da fila.
export const montarFila = (painel, { agenteLe = true, indo = [] } = {}) => {
  const naVenda = painel?.sale?.waiting || [];
  // A mesma pessoa não aparece duas vezes: quem já espera no Direct sai dos comentários.
  const jaContados = [
    ...indo,
    ...naVenda.map(({ comment }) => comment?.comment_id),
  ];
  const itens = (painel?.to_see || []).filter(
    ({ id }) => !jaContados.includes(id)
  );
  const lendo = lendoAgora(painel) > 0;

  const antigos = itens.filter(({ kind, read }) => kind === 'older' && !read);
  const naoPediam = itens.filter(
    ({ kind, read, waiting }) =>
      waiting === false && (kind === 'older' ? read : kind !== 'waiting')
  );
  const recebemJuntas = itens.filter(item => item.can_send_all);
  const recusadas = itens.filter(item => item.can_retry);
  const semEnvio = itens.filter(item => item.can_turn_on_private);
  const deAntes = itens.filter(({ kind }) => kind === 'waiting');

  const deUmaVez = agenteLe && !painel?.read_old;
  const grupos = [
    recebemJuntas.length > 1 &&
      grupo('MANDAR_TODOS', 'mandar-todos', recebemJuntas),
    recusadas.length > 1 && grupo('DE_NOVO', 'de-novo', recusadas),
    semEnvio.length &&
      grupo(
        semEnvio.some(({ kind }) => kind === 'queue_off')
          ? 'LIGAR_FILA'
          : 'LIGAR',
        'ligar',
        semEnvio
      ),
    deUmaVez &&
      deAntes.length &&
      grupo('ANTES', 'deixar-com-o-agente', deAntes),
  ].filter(Boolean);

  const fora = new Set([
    ...antigos,
    ...naoPediam,
    ...grupos.flatMap(linha => linha.itens),
    ...(lendo ? deAntes : []),
  ]);
  const pessoas = itens
    .filter(item => !fora.has(item))
    .map(item => ({
      id: item.id,
      item,
      acao: 'responder',
      ...linhaDaPessoa(item, recebemJuntas.length > 1),
    }));

  return {
    linhas: [...naVenda.map(linhaDaVenda), ...grupos, ...pessoas].sort(
      (a, b) => ORDEM.indexOf(a.tipo) - ORDEM.indexOf(b.tipo)
    ),
    antigos,
    naoPediam,
    escondidos: painel?.hidden || [],
  };
};
