// Guia da Plataforma — LOCAL message store for the global guide widget.
//
// Self-contained reactive store (NOT a Vuex module → no store/index.js change, update-safe). The
// thread is global (not conversation-scoped) and ephemeral. Records mirror the components-next
// copilot bubble shape; assistant records also carry `navigation` (the screen the guide suggests)
// and `acao` (the action the guide proposes, which only runs after an explicit confirmation).
import { reactive, readonly, markRaw } from 'vue';
import { criarAnexosDaConversa } from './anexosDaConversa';
import { sortearPedido } from './sortearPedido';

const state = reactive({
  messages: [],
  // #857 — arquivos anexados nesta conversa: { id, nome, estado, signedId }.
  // Valem para a conversa inteira: o Guia lê todos a cada pergunta.
  // #895 — e também { tipo, previa, turno }: `previa` é a miniatura da foto
  // (endereço local do navegador) e `turno` é a mensagem que levou o arquivo —
  // `null` enquanto ele espera no campo de digitar.
  arquivos: [],
  // #861 — a conversa guardada no servidor. `null` até a primeira pergunta
  // (o servidor abre a conversa e devolve o id) ou depois de "Nova conversa".
  conversaId: null,
  // #859 — a pergunta que ainda espera resposta do servidor: { chave, conta, id,
  // dono }. Fica aqui, e não em quem perguntou, porque a conversa embutida numa
  // tela sai junto com a tela: quem pergunta "solta" o pedido ao sair, e o painel
  // lateral (que está sempre montado) adota e termina de buscar a resposta.
  // `id` chega quando o servidor aceita a pergunta; `dono` é quem está buscando.
  pendente: null,
});

let nextPendente = 1;

// O Guia lê no máximo 5 arquivos por conversa
// (`Autonomia::Guide::Arquivos::MAX_POR_TURNO`): a tela recusa o sexto com
// aviso, em vez de o servidor ignorá-lo em silêncio.
export const MAX_ANEXOS_POR_CONVERSA = 5;
// O que o Guia lê: o campo do chat e o campo da tela de Automações aceitam o mesmo.
export const TIPOS_DE_ANEXO =
  '.pdf,.docx,.xlsx,.pptx,.csv,.txt,.md,.json,image/png,image/jpeg,image/webp,image/gif';

let nextId = 1;

const anexos = criarAnexosDaConversa(state);
const { arquivosPendentes, levarAnexos, recolocarAnexos } = anexos;

// Acima disso não é recado para quem usa: é dump, stack trace ou corpo de resposta.
const MOTIVO_MAX_CARACTERES = 160;

// Procura uma sequência de EXATAMENTE 3 dígitos cujo valor caia em 100–599, o
// formato de um status HTTP. Varredura caractere a caractere porque regex é
// proibido neste repositório.
const temStatusHttp = texto => {
  let inicio = -1;

  for (let i = 0; i <= texto.length; i += 1) {
    const ehDigito = i < texto.length && texto[i] >= '0' && texto[i] <= '9';

    if (ehDigito) {
      if (inicio === -1) inicio = i;
    } else if (inicio !== -1) {
      const bloco = texto.slice(inicio, i);
      const numero = Number(bloco);
      if (bloco.length === 3 && numero >= 100 && numero <= 599) return true;
      inicio = -1;
    }
  }

  return false;
};

// O erro cru da plataforma às vezes é um recado ("Este funil não existe mais"),
// e às vezes é a tradução de um status para quem nunca vai olhar um log ("A
// plataforma respondeu 422."). Só o primeiro tipo ajuda. Devolve '' quando o
// motivo não serve, e aí quem chama mostra o texto genérico.
// Um passo que deu certo: o Guia mexeu na conta. Aí não tem "Tentar de novo" —
// repetir faria tudo outra vez (o contato em dobro).
export const fezAlgo = execucao =>
  Boolean(execucao?.passos?.some(passo => passo.ok));

export const motivoUtilizavel = motivo => {
  if (typeof motivo !== 'string') return '';

  const texto = motivo.trim();
  if (!texto || texto.length > MOTIVO_MAX_CARACTERES) return '';

  return temStatusHttp(texto) ? '' : texto;
};

// Mensagem de quem usa. `content` é o que vai para o histórico do Guia; `texto`
// é o que o balão mostra — numa mensagem só com anexos o histórico leva a frase
// padrão e o balão mostra só os anexos. `contexto` é a tela em que ela pediu, quando o
// pedido esperou para sair (#4086). `comTodos` leva também os anexos que ainda
// não subiram (`levarAnexos`), e `semAnexos` deixa todos no campo.
//
// `voz` (#895): { audio, url, duracao }. O texto chega depois, pela
// transcrição; até lá a mensagem fica fora do histórico (conteúdo vazio).
// #4083 — cada mensagem sorteia o id do pedido dela e o guarda no "Tentar de novo":
// se a primeira ida chegou ao servidor sem a tela saber, a segunda é a mesma.
const addUserMessage = (
  content,
  {
    texto = content,
    voz = null,
    comTodos = false,
    semAnexos = false,
    idDoEnvio = sortearPedido(),
    contexto = null,
  } = {}
) => {
  const id = nextId;
  nextId += 1;
  const record = {
    id,
    message_type: 'user',
    message: { content: voz ? '' : content },
    texto: voz ? '' : texto,
    idDoEnvio,
    contexto,
    anexos: semAnexos ? [] : levarAnexos(id, { todos: comTodos }),
    voz: voz
      ? {
          audio: markRaw(voz.audio),
          url: voz.url,
          duracao: voz.duracao || 0,
          estado: 'transcrevendo',
          texto: '',
          erro: '',
        }
      : null,
  };
  state.messages.push(record);
  return state.messages[state.messages.length - 1];
};

// #895 — o andamento da transcrição de uma mensagem de voz. Pronta, o texto
// falado vira o conteúdo da mensagem (é ele que o Guia lê no histórico).
// Devolve `false` quando a mensagem não existe mais ("Nova conversa").
const marcarVoz = (id, estado, { texto = '', erro = '' } = {}) => {
  const registro = state.messages.find(m => m.id === id);
  if (!registro?.voz) return false;
  registro.voz.estado = estado;
  registro.voz.erro = erro;
  if (estado === 'pronta') {
    registro.voz.texto = texto;
    registro.message.content = texto;
  }
  return true;
};

// O backend manda `navigations`/`artigos` (listas, #636). Durante o deploy blue/green, um pedido
// pode ser respondido por uma instância que ainda só manda o campo singular antigo (`navigation`/
// `artigo`) — a tela recebe as duas formas e nunca perde o botão por causa disso. Sem regex: é
// só "a lista veio e tem item" ou "sobrou o singular".
const paraLista = (lista, unico) => {
  if (Array.isArray(lista) && lista.length) return lista;
  return unico ? [unico] : [];
};

// #4212 — a mesma ação voltou corrigida: ela toma o lugar da antiga e já traz as que
// esperavam atrás dela. A pessoa não disse "Não": o cartão antigo só deixa de perguntar.
const substituir = m => {
  m.acaoSubstituida = true;
  if (m.acao.fila)
    m.acao = { ...m.acao, fila: { ...m.acao.fila, proximas: [] } };
  if (m.acaoEstado === 'aguardando') m.acaoEstado = 'cancelada';
};

// A que esperava atrás de um cartão que continua sai só da fila dele.
const tirarAsTrocadas = acao => {
  const saiu = pedidoId => acao?.no_lugar_de?.includes(pedidoId);
  state.messages
    .filter(m => m.acao)
    .forEach(m => {
      if (saiu(m.pedidoId)) substituir(m);
      const proximas = m.acao.fila?.proximas || [];
      const ficam = proximas.filter(({ pedido_id: id }) => !saiu(id));
      if (ficam.length < proximas.length)
        m.acao = { ...m.acao, fila: { ...m.acao.fila, proximas: ficam } };
    });
};

// Onde a resposta entra na conversa. -> ela, já na tela.
const colocar = (record, depoisDe, antesDosPedidos) => {
  // #4085 — a próxima ação da fila entra logo abaixo da que foi respondida.
  if (depoisDe) {
    const lugar = state.messages.findIndex(m => m.id === depoisDe) + 1;
    state.messages.splice(lugar, 0, record);
    return state.messages[lugar];
  }
  // A pessoa escreveu depois da última rodada do Guia: essas mensagens viram a
  // pergunta seguinte (`seguinte`), e esta resposta fica antes delas, no lugar
  // em que aconteceu.
  const antes = (antesDosPedidos || []).length
    ? state.messages.findIndex(m => antesDosPedidos.includes(m.pedidoJunto))
    : -1;
  if (antes >= 0) {
    state.messages.splice(antes, 0, record);
    return state.messages[antes];
  }
  state.messages.push(record);
  return record;
};

const addAssistantMessage = ({
  content,
  navigation = null,
  navigations = null,
  acao = null,
  artigo = null,
  artigos = null,
  execucao = null,
  lembrancas = null,
  aviso = null,
  tarefa = null,
  graficos = null,
  revisao = null,
  naConversa = null,
  pedidoId = null,
  acaoEstado = null,
  acaoResultado = null,
  repetir = null,
  idDoEnvio = null,
  retomar = null,
  antesDosPedidos = null,
  depoisDe = null,
} = {}) => {
  const record = {
    id: nextId,
    message_type: 'assistant',
    message: { content },
    // #861 — o pedido que trouxe esta resposta: é com ele que o desfecho da
    // ação fica guardado na conversa.
    pedidoId,
    // As telas que o Guia escolheu, na ordem em que escolheu (#590, #636).
    navigations: paraLista(navigations, navigation),
    // Ação proposta: fica aguardando confirmação e guarda o desfecho depois.
    acao,
    // `ja_foi`: a antiga foi confirmada enquanto o Guia corrigia esta. Ela não pergunta.
    acaoEstado: acao
      ? acaoEstado || (acao.ja_foi ? 'cancelada' : 'aguardando')
      : null,
    acaoResultado,
    // Os artigos da Central que o Guia leu, na ordem de leitura (#617, #636):
    // o link "Ler" de cada um abre o artigo completo dele.
    artigos: paraLista(artigos, artigo),
    // O que o Guia FEZ neste turno (#855), com o desfazer.
    execucao,
    // #933 — o que o Guia anotou neste turno, para o chip "Anotei".
    lembrancas: Array.isArray(lembrancas) ? [...lembrancas] : [],
    // #935 — o Guia falou primeiro: esta resposta é um aviso dele.
    aviso,
    // #936 — a tarefa longa planejada neste turno: o cartão busca o resto pelo id.
    tarefa,
    // #3158 — os gráficos do relatório, com os números da ferramenta. O balão
    // põe cada um no lugar do marcador `[grafico:<id>]`.
    graficos: Array.isArray(graficos) ? [...graficos] : [],
    // #3158 (B8b) — a revisão de conversas começada neste turno: o cartão
    // acompanha pelo id e mostra os motivos no fim.
    revisao,
    // #4253 — o que a mão da pessoa faz (ler o QR Code do WhatsApp), num cartão.
    naConversa,
    // A pergunta que o "Tentar de novo" manda outra vez, quando a resposta não
    // veio (falha, Guia fora do ar ou resposta retida) e o Guia não fez nada.
    repetir,
    // O id da pergunta que não se sabe se chegou: ela vai de novo com ele.
    idDoEnvio,
    // A resposta se perdeu no caminho: o "Tentar de novo" volta a buscar a
    // do mesmo pedido ({ id, pergunta }), em vez de pedir outra vez.
    retomar,
    // Os pedidos das mensagens que vieram depois desta resposta (`seguinte`).
    antesDosPedidos: antesDosPedidos || [],
  };
  nextId += 1;
  tirarAsTrocadas(acao);
  // #4085 — a que chegou parada não pergunta: a de trás aparece junto, sem esperar
  // por uma resposta que não vem.
  const atras = acao?.ja_foi ? acao.fila?.proximas || [] : [];
  if (atras.length)
    record.acao = { ...acao, fila: { ...acao.fila, proximas: [] } };
  const naTela = colocar(record, depoisDe, antesDosPedidos);
  if (atras.length) {
    const [{ pedido_id: pedidoDela, ...dela }, ...proximas] = atras;
    addAssistantMessage({
      content: '',
      acao: { ...dela, fila: { ...dela.fila, proximas } },
      pedidoId: pedidoDela,
      depoisDe: record.id,
    });
  }
  return naTela;
};

// A mensagem que a pessoa mandou enquanto o Guia trabalhava ganha o pedido
// dela, para a resposta saber se fica antes ou depois.
//
// Se a resposta que devia ficar antes dela chegou primeiro, a mensagem desce
// para depois da resposta.
//
// `trabalho`: o pedido em que ela entrou, e que responde por ela (#4086).
const marcarJunto = (id, pedidoId, trabalho = null) => {
  const indice = state.messages.findIndex(m => m.id === id);
  if (indice < 0) return;
  const registro = state.messages[indice];
  registro.pedidoJunto = pedidoId;
  registro.trabalho = trabalho;
  const resposta = state.messages.findIndex(m =>
    m.antesDosPedidos?.includes(pedidoId)
  );
  if (resposta <= indice) return;
  state.messages.splice(indice, 1);
  state.messages.splice(resposta, 0, registro);
};

// A mensagem que não entrou na resposta que chegou enquanto ela esperava desce para
// o fim: é na ordem em que o Guia a lê.
const descerParaDepoisDaResposta = id => {
  const indice = state.messages.findIndex(m => m.id === id);
  const resposta = state.messages.findLastIndex(
    m => m.message_type === 'assistant'
  );
  if (indice < 0 || resposta <= indice) return;
  state.messages.push(...state.messages.splice(indice, 1));
};

// A mensagem repetida cuja resposta já está na tela fica logo antes dela. -> se está.
const subirParaAntesDaResposta = (id, pedidoId) => {
  const indice = state.messages.findIndex(m => m.id === id);
  const resposta = state.messages.findIndex(m => m.pedidoId === pedidoId);
  if (resposta < 0) return false;
  if (indice > resposta) {
    state.messages.splice(resposta, 0, ...state.messages.splice(indice, 1));
  }
  return true;
};

// O pedido da mensagem repetida não deu certo: ela e o aviso vão para o fim, onde o
// "Tentar de novo" aparece. A que virou a pergunta seguinte fica depois do aviso: ele
// não é dela.
const levarFalhaAoFim = (id, pedidoId) => {
  const mensagem = state.messages.find(m => m.id === id);
  const falha = state.messages.find(m => m.pedidoId === pedidoId && m.repetir);
  if (!mensagem || !falha) return;
  if (falha.antesDosPedidos.includes(mensagem.pedidoJunto)) return;
  const resto = state.messages.filter(m => ![mensagem, falha].includes(m));
  state.messages.splice(0, state.messages.length, ...resto, mensagem, falha);
};

const revogar = url => {
  if (url) URL.revokeObjectURL(url);
};

// As perguntas que esta falha deixou sem resposta: as que vieram depois da última
// resposta do Guia. A que ainda não saiu, ou não foi enviada, não é dela.
const perguntasDaFalha = falha => {
  const antes = state.messages.slice(0, state.messages.indexOf(falha));
  const ultima = antes.findLastIndex(
    m => m.message_type === 'assistant' && !m.aviso
  );
  return antes
    .slice(ultima + 1)
    .filter(m => m.message_type === 'user' && !m.esperando && !m.naoEnviada);
};

// "Tentar de novo": o aviso da falha sai, e as perguntas dela vão para o fim, onde a
// resposta entra logo depois.
const tirarFalha = id => {
  const falha = state.messages.find(m => m.id === id);
  if (!falha) return;
  const perguntas = perguntasDaFalha(falha);
  const resto = state.messages.filter(
    m => m !== falha && !perguntas.includes(m)
  );
  state.messages.splice(0, state.messages.length, ...resto, ...perguntas);
};

// As mensagens que o Guia leu como uma pergunta só viram uma só na tela também, com os
// arquivos de todas: é assim que a conversa guardada as mostra depois.
const juntarPerguntas = perguntas => {
  const [primeira, ...outras] = perguntas;
  // O balão tem um tocador: o primeiro áudio fica nele, e dos outros fica o que foi dito.
  const comVoz = perguntas.find(m => m.voz);
  perguntas.filter(m => m !== comVoz).forEach(m => revogar(m.voz?.url));
  Object.assign(primeira, {
    message: { content: perguntas.map(m => m.message.content).join('\n\n') },
    texto: perguntas
      .map(m => m.texto || (m === comVoz ? '' : m.voz?.texto))
      .filter(Boolean)
      .join('\n\n'),
    anexos: perguntas.flatMap(m => m.anexos),
    voz: comVoz?.voz || null,
    contexto: perguntas.at(-1).contexto,
  });
  const ids = outras.map(m => m.id);
  state.arquivos
    .filter(item => ids.includes(item.turno))
    .forEach(item => {
      item.turno = primeira.id;
    });
  state.messages.splice(
    0,
    state.messages.length,
    ...state.messages.filter(m => !ids.includes(m.id))
  );
  return primeira;
};

// O aviso que trouxe um gráfico, ou cuja ação já rodou, conta algo que a pessoa não
// pode perder: ele fica.
const trouxeAlgo = ({ acao, acaoEstado, graficos }) =>
  Boolean(graficos?.length) ||
  (Boolean(acao && acaoEstado) && acaoEstado !== 'aguardando');

// A pergunta que falhou vai outra vez na mesma mensagem, sem repetir o balão. A ida que
// não se sabe se chegou leva o mesmo id; a que falhou no servidor leva outro. -> `null`
// quando a mensagem não está na tela, ou quando o aviso fica (`trouxeAlgo`).
const repetirPergunta = id => {
  const falha = state.messages.find(m => m.id === id);
  if (!falha) return null;
  if (trouxeAlgo(falha)) return null;
  const perguntas = perguntasDaFalha(falha);
  const texto = perguntas.map(m => m.message.content).join('\n\n');
  let registro = perguntas.findLast(m => m.message.content === falha.repetir);
  if (!registro && texto !== falha.repetir) return null;
  registro ||= juntarPerguntas(perguntas);
  tirarFalha(id);
  Object.assign(registro, {
    idDoEnvio: falha.idDoEnvio || sortearPedido(),
    pedidoJunto: null,
    pedidoDaPergunta: null,
  });
  return registro;
};

const temPedido = pedidoId =>
  state.messages.some(m => m.pedidoDaPergunta === pedidoId);

// Quantas vezes a pessoa já escreveu isto nesta conversa.
const vezesQueEscreveu = texto =>
  state.messages.filter(
    m => m.message_type === 'user' && m.message.content === texto
  ).length;

// A mensagem do meio que faltou na conversa reaberta volta para a tela. Já
// respondida junto com outra, fica antes daquela resposta. `mostra` é o que o balão
// diz, e `arquivos`, os que foram com ela. -> o id dela.
const devolverPergunta = (
  content,
  { mostra = content, juntoDe = null, arquivos = [], idDoEnvio = null } = {}
) => {
  const id = nextId;
  nextId += 1;
  const registro = {
    id,
    message_type: 'user',
    message: { content },
    texto: mostra,
    idDoEnvio,
    anexos: recolocarAnexos(id, arquivos),
    voz: null,
  };
  const resposta = juntoDe
    ? state.messages.findIndex(m => m.pedidoId === juntoDe)
    : -1;
  state.messages.splice(
    resposta < 0 ? state.messages.length : resposta,
    0,
    registro
  );
  return id;
};

// O texto das mensagens que viraram a pergunta seguinte, na ordem em que o servidor
// as juntou: é o que o "Tentar de novo" dela manda outra vez. A que a tela não soube
// que chegou é achada pelo id com que saiu.
const textoDosPedidos = pedidos =>
  (pedidos || [])
    .map(id =>
      state.messages.find(
        m =>
          m.message_type === 'user' &&
          (m.pedidoJunto === id || m.idDoEnvio === id)
      )
    )
    .filter(Boolean)
    .map(m => m.message.content)
    .join('\n\n') || null;

// O que a pessoa tinha na tela ao escrever: `criar` diz da primeira vez, e a mensagem que
// vai outra vez leva o mesmo.
const contextoDaPergunta = (id, criar) => {
  const registro = state.messages.find(m => m.id === id);
  if (!registro) return criar();
  registro.contexto ||= criar();
  return registro.contexto;
};

// O áudio e as miniaturas vivem na memória do navegador até alguém soltar.
const reset = () => {
  const enderecos = new Set([
    ...state.messages.map(m => m.voz?.url),
    ...state.arquivos.map(item => item.previa),
  ]);
  enderecos.forEach(revogar);
  state.messages.splice(0, state.messages.length);
  state.arquivos.splice(0, state.arquivos.length);
  state.conversaId = null;
  state.pendente = null;
};

const definirConversa = id => {
  state.conversaId = id || null;
};

const conversaAtual = () => state.conversaId;

// #4253 — o cartão do que só a pessoa faz já resolve: não precisa pedir de novo.
const semNadaFeito = (turno, aviso, avisos, pergunta) =>
  turno.na_conversa
    ? { content: avisos.sigaOCartao, repetir: null }
    : { content: aviso, repetir: pergunta };

// O turno que não trouxe resposta: se o Guia mexeu na conta, planejou uma tarefa
// longa (#936) ou começou uma revisão de conversas (#3158, paga), diz isso e não
// oferece repetir; senão, o aviso de sempre com o "Tentar de novo".
const semResposta = (turno, aviso, avisos, pergunta) =>
  fezAlgo(turno.execucao) || turno.tarefa || turno.revisao
    ? { content: avisos.fezSemResposta, repetir: null }
    : semNadaFeito(turno, aviso, avisos, pergunta);

// #4253 — reaberta a conversa, o cartão não refaz o pedido sozinho.
const cartaoGuardado = ({ na_conversa: cartao }) =>
  cartao ? { ...cartao, reaberta: true } : null;

// #861 — a resposta de um turno guardado, no formato de `addAssistantMessage`.
// Retida e falha mostram o mesmo aviso que a tela mostrou na hora.
const respostaDoTurno = (turno, avisos, pergunta = turno.pergunta) => {
  if (turno.status === 'done') {
    return {
      content: turno.resposta,
      navigations: turno.navegacoes,
      artigos: turno.artigos,
      acao: turno.acao,
      acaoEstado: turno.acao_estado,
      acaoResultado: turno.acao_resultado,
      execucao: turno.execucao,
      tarefa: turno.tarefa || null,
      graficos: turno.graficos || null,
      revisao: turno.revisao || null,
      naConversa: cartaoGuardado(turno),
      pedidoId: turno.pedido_id,
      aviso: turno.aviso_id ? { id: turno.aviso_id } : null,
    };
  }
  if (turno.status === 'retido') {
    return {
      navigations: turno.navegacoes,
      artigos: turno.artigos,
      acao: turno.acao,
      acaoEstado: turno.acao_estado,
      acaoResultado: turno.acao_resultado,
      execucao: turno.execucao,
      tarefa: turno.tarefa || null,
      // #3158 — o número veio da ferramenta, não do modelo: o gráfico fica.
      graficos: turno.graficos || null,
      // #3158 (B8b) — a revisão começou e gasta mesmo sem texto: o cartão fica.
      revisao: turno.revisao || null,
      naConversa: cartaoGuardado(turno),
      pedidoId: turno.pedido_id,
      // O Guia mexeu na conta: o cartão mostra, e repetir faria duas vezes.
      ...semResposta(turno, avisos.retido, avisos, pergunta),
    };
  }
  if (turno.status === 'failed') {
    return {
      execucao: turno.execucao || null,
      tarefa: turno.tarefa || null,
      graficos: turno.graficos || null,
      revisao: turno.revisao || null,
      naConversa: cartaoGuardado(turno),
      pedidoId: turno.pedido_id,
      ...semResposta(
        turno,
        turno.fora_do_ar ? avisos.indisponivel : avisos.falhou,
        avisos,
        pergunta
      ),
    };
  }
  return null;
};

const mensagemDaPessoa = turno => {
  const id = nextId;
  nextId += 1;
  state.messages.push({
    id,
    message_type: 'user',
    message: { content: turno.pergunta },
    texto: turno.pergunta,
    pedidoDaPergunta: turno.pedido_id,
    // A mensagem do meio do trabalho: a resposta que veio antes dela a acha por aqui.
    pedidoJunto: turno.junto_de ? turno.pedido_id : null,
    trabalho: turno.junto_de || null,
    anexos: (turno.anexos || []).map((anexo, indice) => ({
      id: `${turno.pedido_id}-${indice}`,
      nome: anexo.nome,
      tipo: anexo.tipo,
      previa: null,
    })),
    voz: null,
  });
};

// #861 — reabre uma conversa guardada: os turnos viram as mesmas mensagens
// que a tela montou na hora. A foto volta sem miniatura (o arquivo é apagado
// em 1 dia) e o áudio de voz não é guardado — fica o texto falado.
// Devolve o pedido ainda pendente, se houver, para a tela continuar buscando.
const hidratar = (conversa, avisos = {}) => {
  // O que espera no campo de digitar continua lá: a pessoa pode ter anexado
  // enquanto a conversa abria. Só sai o que era da conversa anterior.
  [
    ...state.messages.map(m => m.voz?.url),
    ...state.arquivos.filter(item => item.turno).map(item => item.previa),
  ].forEach(revogar);
  state.messages.splice(0, state.messages.length);
  const pendentes = arquivosPendentes();
  state.arquivos.splice(0, state.arquivos.length, ...pendentes);
  state.conversaId = conversa?.id || null;
  // A pergunta que esperava resposta era da conversa que saiu (#859).
  state.pendente = null;
  let pendente = null;
  const turnos = conversa?.turnos || [];
  // A mensagem que a pessoa mandou enquanto o Guia trabalhava aparece no lugar
  // do turno que a respondeu, na ordem em que ela escreveu, antes da resposta.
  // A junta cujo turno não está na conversa aparece sozinha.
  const pais = new Set(turnos.filter(t => !t.junto_de).map(t => t.pedido_id));
  turnos.forEach(turno => {
    if (turno.junto_de && pais.has(turno.junto_de)) return;
    if (turno.junto_de) {
      mensagemDaPessoa(turno);
      return;
    }
    // #935 — o aviso do Guia não tem pergunta: só a fala dele entra. #4085 — nem
    // a ação que não foi a primeira da fila: só o cartão dela.
    if (turno.aviso_id || turno.acao?.fila?.posicao > 1) {
      const resposta = respostaDoTurno(turno, avisos);
      if (resposta) addAssistantMessage(resposta);
      return;
    }
    const grupo = turnos.filter(
      t => t === turno || t.junto_de === turno.pedido_id
    );
    const pergunta = grupo.map(t => t.pergunta).join('\n\n');
    const resposta = respostaDoTurno(turno, avisos, pergunta);
    // A que falhou e foi repetida em seguida aparece uma vez, com o desfecho da repetição.
    // Com arquivo, fica: duas fotos sem legenda levam a mesma frase e não são a mesma.
    const seguinte = turnos
      .slice(turnos.indexOf(turno) + 1)
      .find(t => !t.junto_de && !t.aviso_id);
    const repetida =
      resposta?.repetir &&
      seguinte?.pergunta === pergunta &&
      !grupo.some(t => t.anexos?.length);
    if (repetida && !trouxeAlgo(resposta)) return;
    grupo.forEach(mensagemDaPessoa);
    if (resposta) addAssistantMessage(resposta);
    pendente = turno.status === 'pending' ? turno.pedido_id : null;
  });
  return pendente;
};

// #4084 — os avisos que chegaram com a conversa na tela entram no fim dela. O resto
// fica como está: uma pergunta que não chegou ao servidor só existe aqui.
const acrescentarAvisos = turnos => {
  const naTela = new Set(state.messages.map(m => m.aviso?.id).filter(Boolean));
  turnos
    .filter(turno => !naTela.has(turno.aviso_id))
    .map(turno => respostaDoTurno(turno, {}))
    .filter(Boolean)
    .forEach(resposta => addAssistantMessage(resposta));
};

// #4085 — a pergunta repetida depois de a pessoa já ter respondido uma ação da fila
// em outra aba: os cartões entram logo abaixo da resposta, como na conversa reaberta.
const acrescentarDaFila = (turnos, abaixoDe) =>
  turnos
    .map(turno => respostaDoTurno(turno, {}))
    .filter(Boolean)
    .reduce(
      (depoisDe, resposta) => addAssistantMessage({ ...resposta, depoisDe }).id,
      abaixoDe
    );

// #859 — ciclo da pergunta pendente. Toda função recebe a `chave` (ou o dono)
// e não faz nada quando o pendente já é outro ou sumiu ("Nova conversa", troca
// de conta): resposta velha nunca entra na conversa nova.
const abrirPendente = (conta, dono) => {
  const chave = nextPendente;
  nextPendente += 1;
  state.pendente = { chave, conta, id: null, dono };
  return chave;
};

const pendenteAtivo = chave => state.pendente?.chave === chave;

// `pergunta`: o que foi perguntado neste pedido, para o "Tentar de novo".
const registrarPedidoPendente = (chave, id, pergunta = null) => {
  if (!pendenteAtivo(chave)) return;
  state.pendente.id = id;
  if (pergunta) state.pendente.pergunta = pergunta;
};

const perguntaPendente = chave =>
  pendenteAtivo(chave) ? state.pendente.pergunta || null : null;

const soltarPendente = dono => {
  if (state.pendente?.dono === dono) state.pendente.dono = null;
};

// Só adota pedido sem dono, que o servidor já aceitou, da mesma conta.
const adotarPendente = (conta, dono) => {
  const pendente = state.pendente;
  if (!pendente || pendente.dono || !pendente.id || pendente.conta !== conta)
    return null;
  pendente.dono = dono;
  return { chave: pendente.chave, id: pendente.id };
};

const fecharPendente = chave => {
  if (pendenteAtivo(chave)) state.pendente = null;
};

const temPendente = () => Boolean(state.pendente);

// Os estados em que a pessoa já respondeu: a próxima da fila aparece.
const RESPONDIDA = ['feita', 'falhou', 'sem_certeza', 'cancelada'];

// Os cartões da mesma fila, que ficam juntos na conversa. A posição 1 abre outra.
const cartoesDaFila = registro => {
  const filaEm = lugar => state.messages[lugar]?.acao?.fila;
  let inicio = state.messages.findIndex(m => m.id === registro.id);
  let fim = inicio + 1;
  while (filaEm(inicio).posicao > 1 && filaEm(inicio - 1)) inicio -= 1;
  while (filaEm(fim)?.posicao > 1) fim += 1;
  return state.messages.slice(inicio, fim);
};

// #4085 — com várias ações propostas, a pessoa responde uma de cada vez, na ordem.
// Se uma conferida depois não foi feita, ela volta a perguntar, e a que já esperava
// abaixo volta para a fila: nunca há duas perguntas, e nenhuma se perde.
const umaPorVez = registro => {
  if (!registro.acao?.fila) return;
  const cartoes = cartoesDaFila(registro);
  const [daVez, ...sobram] = cartoes.filter(m => m.acaoEstado === 'aguardando');
  const guardadas = [
    ...sobram.map(({ acao, pedidoId }) => ({ ...acao, pedido_id: pedidoId })),
    ...cartoes.flatMap(m => m.acao.fila.proximas || []),
  ].sort((a, b) => a.fila.posicao - b.fila.posicao);
  if (!guardadas.length) return;
  const deCima = cartoes.filter(
    m => m.acao.fila.posicao < guardadas[0].fila.posicao
  );
  // Uma de cima ainda está sendo feita ou conferida: pode voltar a perguntar.
  if (!daVez && !deCima.every(m => RESPONDIDA.includes(m.acaoEstado))) return;

  const guardarEm = (acao, proximas) => ({
    ...acao,
    fila: { ...acao.fila, proximas },
  });
  cartoes.forEach(m => {
    m.acao = guardarEm(m.acao, m.id === daVez?.id ? guardadas : []);
  });
  sobram.forEach(({ id }) =>
    state.messages.splice(
      state.messages.findIndex(m => m.id === id),
      1
    )
  );
  if (daVez) return;

  const [{ pedido_id: pedidoId, ...acao }, ...proximas] = guardadas;
  const proxima = addAssistantMessage({
    content: '',
    acao: guardarEm(acao, proximas),
    pedidoId,
    depoisDe: deCima.at(-1).id,
  });
  proxima.chegouEm = Date.now();
};

// Devolve `false` quando o registro não existe mais — troca de conta ou "Nova
// conversa" durante os segundos da execução. Quem chama precisa saber disso:
// a ação já rodou no servidor, e sem esse retorno o desfecho sumia em silêncio.
const marcarAcao = (id, estado, resultado = null, tela = null) => {
  const registro = state.messages.find(m => m.id === id);
  if (!registro) return false;
  registro.acaoEstado = estado;
  registro.acaoResultado = resultado;
  // #4083 — onde ver se foi feito, quando nem o servidor sabe.
  registro.acaoTela = tela;
  registro.acaoConferindo = false;
  umaPorVez(registro);
  return true;
};

// #4212 — o toque chegou depois de a ação voltar corrigida em outro cartão: nada foi
// feito. Sem o cartão novo nesta tela, quem a mostra busca a conversa (`semACorrigida`).
// Em outra conversa (#4085), o cartão diz isso e leva até ela.
const marcarCorrigida = (id, conversaId = null, ondeVer = null) => {
  const registro = state.messages.find(m => m.id === id);
  if (!registro) return false;
  registro.acaoEstado = 'cancelada';
  registro.acaoConferindo = false;
  if (conversaId !== state.conversaId)
    registro.acao = {
      ...registro.acao,
      mudou: { conversa_id: conversaId, onde_ver: ondeVer },
    };
  substituir(registro);
  return true;
};

const semACorrigida = () =>
  state.messages.some(
    m =>
      m.acaoSubstituida &&
      !m.acao.mudou &&
      !state.messages.some(outra =>
        outra.acao?.no_lugar_de?.includes(m.pedidoId)
      )
  );

// #4085 — a hora marcada passou: o servidor devolve o que o cartão mostra agora.
// Os botões trocam de lugar, e o segundo toque de um toque duplo não vale.
const atualizarDescricao = (id, descricao) => {
  const registro = state.messages.find(m => m.id === id);
  if (!registro) return;
  // #4212 — a que chegou parada já teve o toque dela: agora pergunta como as outras.
  registro.acao = { ...registro.acao, descricao, ja_foi: false };
  registro.trocouEm = Date.now();
};

// #4083 — o pedido saiu e ninguém sabe ainda no que deu: a ação segue em
// `executando`, e quem a mostra (a voz) pode dizer que está conferindo.
const conferindoAcao = id => {
  const registro = state.messages.find(m => m.id === id);
  if (registro) registro.acaoConferindo = true;
};

// #4085 — o cartão desfeito continua desfeito quando a conversa é montada de novo em outra tela.
const atualizarExecucao = execucao =>
  state.messages
    .filter(m => m.execucao?.id === execucao.id)
    .forEach(m => {
      m.execucao = execucao;
    });

// Ligou ou desligou a automação que tinha ficado pausada: o cartão acompanha.
const marcarAutomacao = (id, ligada) =>
  state.messages.forEach(m => {
    (m.execucao?.relatorio?.conflitos || [])
      .filter(c => c.motivo === 'ficou_pausada' && c.id === id)
      .forEach(c => {
        c.ligada = ligada;
      });
  });

// #933 — a pessoa tocou em "Esquecer" no chip: a anotação já saiu do servidor.
const esquecerLembranca = (mensagemId, memoriaId) => {
  const registro = state.messages.find(m => m.id === mensagemId);
  if (!registro) return;
  registro.lembrancas = registro.lembrancas.filter(
    lembranca => lembranca.id !== memoriaId
  );
};

export const useAutonomiaGuideStore = () => ({
  messages: readonly(state).messages,
  arquivos: readonly(state).arquivos,
  ...anexos,
  addUserMessage,
  marcarVoz,
  addAssistantMessage,
  marcarJunto,
  descerParaDepoisDaResposta,
  subirParaAntesDaResposta,
  levarFalhaAoFim,
  tirarFalha,
  repetirPergunta,
  contextoDaPergunta,
  temPedido,
  vezesQueEscreveu,
  devolverPergunta,
  textoDosPedidos,
  perguntaPendente,
  marcarAcao,
  marcarCorrigida,
  semACorrigida,
  atualizarDescricao,
  conferindoAcao,
  atualizarExecucao,
  marcarAutomacao,
  esquecerLembranca,
  reset,
  hidratar,
  acrescentarAvisos,
  acrescentarDaFila,
  definirConversa,
  conversaAtual,
  pendente: () => readonly(state).pendente,
  temPendente,
  abrirPendente,
  pendenteAtivo,
  registrarPedidoPendente,
  soltarPendente,
  adotarPendente,
  fecharPendente,
});

export default useAutonomiaGuideStore;
