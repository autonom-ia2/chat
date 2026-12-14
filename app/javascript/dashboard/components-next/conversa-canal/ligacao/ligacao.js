import { CRM_AI_INTEGRATION_ID } from 'dashboard/helper/crmAiKey';

// Registro de ligação do WhatsApp (#1702). O servidor grava uma mensagem de aviso
// (activity) com content_attributes.waha_call_summary =
// { call_id, outcome: 'missed' | 'rejected' | 'accepted', is_video, at }.
// Com a pele, a linha de aviso vira o cartão de ligação do app.

export const RESULTADOS = ['missed', 'rejected', 'accepted'];

const naEspera = valor => valor === true || Number.isFinite(valor);
const segundosDeEspera = valor => (Number.isFinite(valor) ? valor : null);
// Por que a ligação feita não virou conversa (#3509).
export const MOTIVOS_DE_SAIDA = [
  'ocupado',
  'recusada',
  'nao_atendeu',
  'nao_chegou',
  'cancelada',
  // O áudio não subiu ou a sessão parou antes de o cliente atender: "a ligação caiu", como no cartão.
  'caiu',
];

// #3530: só a linha em que a agente de IA atendeu, ou ia atender e não pôde ({ nome, motivo }), traz isto. As outras
// ficam com o resumo de sempre.
const daAgenteIa = resumo => {
  const extras = {};
  if (resumo.agenteIa === true)
    Object.assign(extras, { agenteIa: true, encerrada: resumo.ended === true });
  if (resumo.iaNaoAtendeu?.nome) extras.iaNaoAtendeu = resumo.iaNaoAtendeu;
  if (extras.agenteIa || extras.iaNaoAtendeu)
    extras.callId = resumo.callId || '';
  return extras;
};

export const resumoDaLigacao = atributos => {
  const resumo = atributos?.wahaCallSummary;
  const chamando = resumo?.direcao === 'saida' && resumo.outcome === 'ringing';
  if (!resumo || (!RESULTADOS.includes(resumo.outcome) && !chamando))
    return null;
  return {
    resultado: resumo.outcome,
    video: Boolean(resumo.isVideo),
    // `at` é iso8601; a hora do cartão usa segundos, como o created_at.
    quando: resumo.at ? Math.floor(Date.parse(resumo.at) / 1000) || null : null,
    // Atendida pelo painel (#3502): quem atendeu, quanto durou (s), se caiu; ou atendida no celular.
    agente: resumo.agente || '',
    duracao: Number.isFinite(resumo.duracao) ? resumo.duracao : null,
    caiu: resumo.caiu === true,
    noCelular: resumo.noCelular === true,
    // Espera e passagem (#3512): quem passou a ligação; se o cliente desligou na música, ou se ninguém pôde atender e
    // o painel encerrou. O servidor grava os segundos de espera, ou true quando não sabe quanto foi.
    passadaPor: resumo.passadaPor || '',
    desligouNaEspera: naEspera(resumo.emEspera),
    semNinguem: naEspera(resumo.semNinguem),
    esperou: segundosDeEspera(resumo.emEspera ?? resumo.semNinguem),
    // Ligação feita pelo atendente (#3509): a linha fica do lado da empresa, com o motivo de não ter falado.
    deSaida: resumo.direcao === 'saida',
    // Quem ligou: depois de passada a um colega, `agente` é quem ficou com a ligação.
    feitaPor: resumo.feitaPor || resumo.agente || '',
    // A feita atendida só ganha `ended` no fim (LinhaDeSaida#terminou!): sem ele, ainda estão falando (#3571).
    encerrada: resumo.ended === true,
    motivo: MOTIVOS_DE_SAIDA.includes(resumo.motivo) ? resumo.motivo : '',
    ...daAgenteIa(resumo),
  };
};

// "3 min 12 s" / "45 s", como o cartão do painel. `t` recebe a chave e os valores.
export const duracaoPorExtenso = (segundos, t) => {
  if (!Number.isFinite(segundos)) return '';
  const minutos = Math.floor(segundos / 60);
  const resto = String(segundos % 60).padStart(2, '0');
  return minutos
    ? t('LIGACAO_NO_PAINEL.CONVERSA.MINUTOS', { min: minutos, seg: resto })
    : t('LIGACAO_NO_PAINEL.CONVERSA.SEGUNDOS', { seg: segundos });
};

// Perdida e recusada saem em vermelho, como no app.
export const ligacaoPerdida = resumo =>
  ['missed', 'rejected'].includes(resumo?.resultado);

// Ligação da Cloud API (#1702): a mensagem `voice_call` traz o registro em `call`
// ({ status, direction, recordingUrl… }). Com a pele, a ligação encerrada vira o mesmo
// cartão do app. Fica o balão do Chatwoot quando ele tem o que fazer: tocando ou em
// andamento (entrar na ligação), com gravação (ouvir) e a perdida do cliente (ligar
// de volta) — o cartão do app só informa, e essas ações não podem sumir.
const ENCERRADAS = {
  completed: 'accepted',
  'no-answer': 'missed',
  failed: 'missed',
  rejected: 'rejected',
};
const DE_SAIDA = ['outgoing', 'outbound'];
const DE_ENTRADA = ['incoming', 'inbound'];

// Mesma leitura do balão do Chatwoot: a direção da ligação, ou o lado da mensagem.
const ligacaoDeSaida = (chamada, enviada) => {
  if (DE_SAIDA.includes(chamada?.direction)) return true;
  if (DE_ENTRADA.includes(chamada?.direction)) return false;
  return enviada;
};

// #3759: a ligação da API oficial que a agente de IA atendeu pela porta. Como na WAHA: o selo, "Atendida por Bia", a
// duração e as falas com o resumo ("Tudo o que foi dito"). Só a encerrada chega aqui.
const daAgenteIaNaCloud = chamada => {
  if (!chamada?.agenteIaNome) return {};
  return {
    agenteIa: true,
    encerrada: true,
    agente: chamada.agenteIaNome,
    duracao: Number.isFinite(chamada.durationSeconds)
      ? chamada.durationSeconds
      : null,
    callId: chamada.providerCallId || '',
  };
};

// A agente conversou (duração > 0): atendida, mesmo que a Meta tenha encerrado com motivo de falha (`failed`).
const conversouComAAgente = chamada =>
  Boolean(chamada?.agenteIaNome) && chamada.durationSeconds > 0;

export const resumoDaLigacaoDaCloud = (chamada, enviada) => {
  const resultado = conversouComAAgente(chamada)
    ? 'accepted'
    : ENCERRADAS[chamada?.status];
  if (!resultado) return null;
  return {
    resultado,
    video: false,
    quando: null,
    deSaida: ligacaoDeSaida(chamada, enviada),
    ...daAgenteIaNaCloud(chamada),
  };
};

export const ligacaoDaCloudNoCartao = ({ chamada, enviada, anexos }) => {
  const resumo = resumoDaLigacaoDaCloud(chamada, enviada);
  if (!resumo) return false;
  // #3759: a gravação da ligação da agente toca no próprio cartão (GravacaoDaLigacao), como na WAHA.
  const gravacaoForaDoCartao =
    !chamada?.gravacao?.estado &&
    (Boolean(chamada?.recordingUrl) ||
      (anexos || []).some(anexo => anexo.fileType === 'audio'));
  if (gravacaoForaDoCartao) return false;
  return resumo.deSaida || resumo.resultado === 'accepted';
};

// #3508 — a gravação e o resumo da ligação de voz do WhatsApp (o `call` da linha da ligação).
// O botão "Anotar o que foi combinado" pede à caixa de escrever uma nota privada já começada.
export const ANOTAR_LIGACAO = 'conversaCanal:anotarLigacao';
// #3530: "Escrever para o cliente" põe a mensagem pronta na caixa de escrever já em "Responder" (saindo da nota
// privada, se estava nela), para a mensagem não virar nota sem ninguém perceber. Leva `{ texto, aceito }`: `aceito`
// só é chamado quando o texto entrou (com a resposta travada, quem pediu continua com o botão).
export const ESCREVER_PARA_O_CLIENTE = 'conversaCanal:escreverParaOCliente';

export const GRAVACAO_GUARDADA = ['pronta', 'parcial'];
export const PROBLEMAS_DA_CHAVE = [
  'sem_chave',
  'chave_invalida',
  'sem_credito',
];
// O resumo que não saiu ("não deu") ou nunca foi feito: "Tentar de novo" ou "Resumir" (ResumoSemFazer).
export const RESUMO_SEM_FAZER = ['nao_deu', 'sem_resumo'];

// O que o cartão mostra: o estado da gravação e o do resumo. Gravação guardada ainda sem
// resumo é o resumo começando (o servidor marca "fazendo" logo em seguida).
export const gravacaoDaLigacao = chamada => {
  const gravacao = chamada?.gravacao;
  if (!gravacao?.estado) return null;
  const guardada =
    GRAVACAO_GUARDADA.includes(gravacao.estado) && !!chamada.recordingUrl;
  const estado =
    gravacao.estado === 'a_caminho' && gravacao.atrasada
      ? 'atrasada'
      : gravacao.estado;
  return {
    estado:
      guardada || !GRAVACAO_GUARDADA.includes(estado) ? estado : 'a_caminho',
    guardada,
    avisada: gravacao.equipeAvisada === true,
    parouEm: gravacao.parouEm,
    resumo: guardada ? chamada.resumo?.estado || 'fazendo' : null,
    resumoEm: chamada.resumo?.em || 0,
    quis: chamada.resumo?.quis || '',
    // #3748 (B2): o resumo da ligação feita pela empresa diz o motivo de ter ligado, não o que o cliente quis.
    motivo: chamada.resumo?.motivo === true,
    combinado: chamada.resumo?.combinado || '',
    falas: Array.isArray(chamada.falas) ? chamada.falas : [],
  };
};

// 0:07, 3:12, 1:02:05
export const tempoDaFala = segundos => {
  const total = Math.max(0, Math.floor(Number(segundos) || 0));
  const h = Math.floor(total / 3600);
  const m = Math.floor((total % 3600) / 60);
  const s = String(total % 60).padStart(2, '0');
  return h ? `${h}:${String(m).padStart(2, '0')}:${s}` : `${m}:${s}`;
};

// #3530 — o nome de quem falou nas falas da ligação: o primeiro nome ("Carlos", "Bia"), como numa conversa. O contato
// salvo só com o número ("+55…", "(11) 9…") fica com o número inteiro (o "+55" sozinho não diria nada). Vazio quando não há nome.
const COMECO_DE_NUMERO = '+(0123456789';
export const nomeNaFala = nome => {
  const inteiro = String(nome || '').trim();
  if (!inteiro || COMECO_DE_NUMERO.includes(inteiro[0])) return inteiro;
  return inteiro.split(' ')[0];
};

// #3606 (P6) — o que a agente de IA e o cliente disseram: as falas guardadas no servidor (`falas_ao_vivo`, que chegam
// com a ligação) e as que chegaram a esta aba depois. Uma fala que veio pelos dois caminhos aparece uma vez só.
export const falasDaAgente = (doServidor, daAba) => {
  const vistas = new Set();
  return [...(doServidor || []), ...(daAba || [])].filter(fala => {
    if (!fala?.texto) return false;
    const chave = `${fala.lado}|${fala.t}|${fala.texto}`;
    if (vistas.has(chave)) return false;
    vistas.add(chave);
    return true;
  });
};

// #3606 (P12) — a primeira mensagem que alguém da empresa mandou ao cliente depois da ligação (`desde`, em segundos):
// a pessoa ou a agente de texto, com o nome de quem escreveu. Não contam a nota privada (o cliente não a vê), a mensagem
// automática sem autor (campanha, automação), nem a que ainda está saindo ou falhou.
const SAIU_PARA_O_CLIENTE = [1, 'outgoing'];
const NAO_SAIU = ['progress', 'failed'];
export const respostaDepoisDaLigacao = (mensagens, desde) => {
  if (!desde) return null;
  return (
    (mensagens || [])
      .filter(
        mensagem =>
          SAIU_PARA_O_CLIENTE.includes(mensagem.message_type) &&
          !mensagem.private &&
          !NAO_SAIU.includes(mensagem.status) &&
          Boolean(mensagem.sender?.available_name || mensagem.sender?.name) &&
          mensagem.created_at >= desde
      )
      .sort((a, b) => a.created_at - b.created_at)[0] || null
  );
};

// O primeiro nome do cliente para a mensagem pronta ("Oi, Carla!"); vazio quando o contato só tem o número.
export const primeiroNomeDoCliente = nome => {
  const primeiro = nomeNaFala(nome);
  return primeiro && !COMECO_DE_NUMERO.includes(primeiro[0]) ? primeiro : '';
};

// Quem administra a conta, para o atendente saber a quem pedir.
export const nomeDeQuemAdministra = agentes => {
  const admin = (agentes || []).find(agente => agente.role === 'administrator');
  return admin?.available_name || admin?.name || '';
};

// O começo da nota privada do "Anotar o que foi combinado". O que já estava escrito na
// nota fica, e o começo entra numa linha nova embaixo.
export const notaDaLigacao = (atual, inicio) => {
  const escrito = (atual || '').trimEnd();
  return escrito ? `${escrito}\n\n${inicio}` : inicio;
};

// O que fazer quando o resumo parou pela chave da OpenAI da conta: o texto de quem resolve
// e o botão dele. Vale para o cartão da conversa e para a faixa da página Ligações.
export const LINK_CREDITO_DA_OPENAI =
  'https://platform.openai.com/settings/organization/billing/overview';

export const TEXTOS_DA_CHAVE = {
  sem_chave: {
    titulo: 'LIGACAO_NO_PAINEL.GRAVACAO.SEM_CHAVE_TITULO',
    texto: 'LIGACAO_NO_PAINEL.GRAVACAO.SEM_CHAVE_TEXTO',
    botao: 'LIGACAO_NO_PAINEL.GRAVACAO.ATIVAR',
    icone: 'i-lucide-sparkles',
    iconeDoBotao: 'i-lucide-key-round',
  },
  chave_invalida: {
    titulo: 'LIGACAO_NO_PAINEL.GRAVACAO.CHAVE_INVALIDA_TITULO',
    texto: 'LIGACAO_NO_PAINEL.GRAVACAO.CHAVE_INVALIDA_TEXTO',
    botao: 'LIGACAO_NO_PAINEL.GRAVACAO.TROCAR_CHAVE',
    icone: 'i-lucide-key-round',
    iconeDoBotao: 'i-lucide-key-round',
  },
  sem_credito: {
    titulo: 'LIGACAO_NO_PAINEL.GRAVACAO.SEM_CREDITO_TITULO',
    texto: 'LIGACAO_NO_PAINEL.GRAVACAO.SEM_CREDITO_TEXTO',
    botao: 'LIGACAO_NO_PAINEL.GRAVACAO.POR_CREDITO',
    icone: 'i-lucide-wallet',
    iconeDoBotao: 'i-lucide-external-link',
  },
};

// Para onde leva o botão: sem crédito, a cobrança da OpenAI (só lá se põe crédito); nos
// outros, a página da chave, que volta para `voltar` depois de salvar (a conversa, pelo
// número, ou "ligacoes", a página Ligações).
export const destinoDaChave = (estado, voltar) => {
  if (estado === 'sem_credito') return { link: LINK_CREDITO_DA_OPENAI };
  return {
    rota: {
      name: 'settings_applications_integration',
      params: { integration_id: CRM_AI_INTEGRATION_ID },
      query: {
        ...(voltar ? { voltar: String(voltar) } : {}),
        // A página da chave diz por que a pessoa está ali (#3508).
        ...(estado === 'chave_invalida' ? { motivo: estado } : {}),
      },
    },
  };
};

// A faixa da página Ligações: um aviso só, no topo, com o estado da chave da ligação
// gravada mais recente que parou por ela. A lista vem da mais nova para a mais antiga.
export const problemaDaChaveNaLista = chamadas => {
  const parada = (chamadas || [])
    .map(chamada =>
      chamada?.agenteIa && !gravacaoDaLigacao(chamada)?.guardada
        ? chamada.resumo?.estado // #3606: o resumo das falas da agente de IA, sem a gravação
        : gravacaoDaLigacao(chamada)?.resumo
    )
    .find(estado => PROBLEMAS_DA_CHAVE.includes(estado));
  return parada || null;
};

// A linha embaixo da ligação na página Ligações. Nada quando não há gravação, e nada nos
// problemas da chave (a faixa do topo cuida deles).
// O `status` de exibição da ligação ainda em curso na página Ligações (CallFinder, `display_status`).
const EM_CURSO_NA_LISTA = ['ringing', 'in-progress'];
export const linhaDaGravacao = chamada => {
  // #3606 (P4/P6): a ligação da agente de IA ganha o resumo das falas dela, sem esperar a gravação. Sem a gravação
  // guardada, a linha nunca fica muda: o resumo, "em instantes" (o servidor marcou "fazendo") ou o caminho para a
  // conversa, onde está tudo o que foi dito.
  const resumo = chamada?.resumo;
  if (chamada?.agenteIa && resumo?.estado === 'pronto' && resumo.quis) {
    return {
      tipo: 'pronto',
      quis: resumo.quis,
      motivo: resumo.motivo === true,
      combinado: resumo.combinado || '',
    };
  }
  const estado = gravacaoDaLigacao(chamada);
  // Só a que ela atendeu e falou: a que o áudio não abriu fecha como perdida e não tem o que mostrar.
  const falouComOCliente = [...EM_CURSO_NA_LISTA, 'completed'].includes(
    chamada?.status
  );
  if (chamada?.agenteIa && !estado?.guardada && falouComOCliente) {
    if (EM_CURSO_NA_LISTA.includes(chamada.status))
      return { tipo: 'ia_ao_vivo', nome: chamada.agenteIa.name || '' };
    return {
      tipo: resumo?.estado === 'fazendo' ? 'ia_fazendo' : 'ia_na_conversa',
    };
  }
  if (!estado) return null;
  if (!estado.guardada) {
    return { tipo: estado.estado, avisada: estado.avisada };
  }
  if (estado.resumo === 'pronto' && estado.quis) {
    return {
      tipo: 'pronto',
      quis: estado.quis,
      motivo: estado.motivo,
      combinado: estado.combinado,
    };
  }
  if (['fazendo', 'nao_deu', 'sem_resumo'].includes(estado.resumo)) {
    return { tipo: estado.resumo };
  }
  return null;
};

// #3508 — a hora de cada ligação na página Ligações no jeito do idioma da conta (13:58 em
// pt_BR, 1:58 PM em en), sem mexer no relativeDayTimestamp global: hoje, a hora; ontem, o
// rótulo que a página passa; neste ano, dia e mês; antes, com o ano.
export const quandoFoiALigacao = (
  segundos,
  ontem,
  idioma,
  agora = new Date()
) => {
  const data = new Date(segundos * 1000);
  const local = String(idioma || 'en').replace('_', '-');
  const mesmoDia = (a, b) => a.toDateString() === b.toDateString();
  if (mesmoDia(data, agora)) {
    return new Intl.DateTimeFormat(local, {
      hour: 'numeric',
      minute: '2-digit',
    }).format(data);
  }
  const vespera = new Date(agora);
  vespera.setDate(agora.getDate() - 1);
  if (mesmoDia(data, vespera)) return ontem;
  const opcoes = { day: 'numeric', month: 'short' };
  if (data.getFullYear() !== agora.getFullYear()) opcoes.year = 'numeric';
  return new Intl.DateTimeFormat(local, opcoes).format(data);
};
