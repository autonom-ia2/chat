// #3532 — o motivo estável que o servidor manda em cada material (`fonte.motivo`, Material::Motivo) vira título, texto e
// no máximo duas ações, nas palavras de quem não entende de tecnologia. Cada texto diz a causa, o que isso muda para o
// agente e UM passo. Ações:
//   contar   → leva à conversa (na criação, o campo da conversa; na página, "Mudar {nome}");
//   arquivo  → escolher um arquivo (troca o material, como o "Mandar outro" de antes);
//   endereco → o campo do site já preenchido com o endereço, para corrigir;
//   ler      → ler de novo;
//   foto     → mandar outra foto.
// Onde a conversa não existe (agente que não aceita mudar conversando, material de post), "contar" vira "arquivo" e o
// texto usa a versão _SEM_CONVERSA; onde o endereço não se corrige, "endereco" vira "arquivo"; onde não se relê, "ler"
// sai. Nenhuma ação leva a um lugar que não existe.
const S = 'AGENTS.JORNADA.PAGINA.SABE.MOTIVO';

export const ACAO = {
  CONTAR: 'contar',
  ARQUIVO: 'arquivo',
  ENDERECO: 'endereco',
  LER: 'ler',
  FOTO: 'foto',
};

const m = (chave, principal, secundaria = null, extra = {}) => ({
  chave,
  principal,
  secundaria,
  ...extra,
});

// `agendavel`: falha passageira, que o servidor lê de novo sozinho uma vez (`nova_leitura_em`). `semConversa`: o texto
// fala da conversa e tem a versão para quando ela não existe.
const MOTIVOS = {
  site_fechado: m('SITE_FECHADO', ACAO.CONTAR, ACAO.ARQUIVO, {
    semConversa: true,
  }),
  site_nao_existe: m('SITE_NAO_EXISTE', ACAO.ENDERECO, ACAO.ARQUIVO),
  site_fora_do_ar: m('SITE_FORA_DO_AR', ACAO.CONTAR, ACAO.ARQUIVO, {
    agendavel: true,
    semConversa: true,
  }),
  site_sem_texto: m('SITE_SEM_TEXTO', ACAO.CONTAR, ACAO.ARQUIVO, {
    semConversa: true,
  }),
  site_nao_e_pagina: m('SITE_NAO_E_PAGINA', ACAO.CONTAR, ACAO.ARQUIVO, {
    semConversa: true,
  }),
  arquivo_sem_texto: m('ARQUIVO_SEM_TEXTO', ACAO.ARQUIVO, ACAO.CONTAR),
  grande_demais: m('GRANDE_DEMAIS', ACAO.ARQUIVO),
  arquivo_estragado: m('ARQUIVO_ESTRAGADO', ACAO.ARQUIVO),
  erro_nosso: m('ERRO_NOSSO', ACAO.CONTAR, ACAO.LER, {
    agendavel: true,
    semConversa: true,
  }),
  // Releitura de um material já aceito que falhou: o agente segue com a versão anterior, nada sumiu.
  ficou_a_anterior: m('FICOU_A_ANTERIOR', ACAO.LER, ACAO.CONTAR, {
    semConversa: true,
  }),
  // A conferência não terminou (a IA não respondeu): não há tentativa sozinha, e ler de novo confere de novo.
  revisao_incompleta: m('REVISAO_INCOMPLETA', ACAO.LER, ACAO.CONTAR, {
    semConversa: true,
  }),
  pouco_para_usar: m('POUCO_PARA_USAR', ACAO.ARQUIVO, ACAO.CONTAR),
  // Legível, mas fala pouco: a Lia e os contratados ainda não usam o "fraca" (regra antiga).
  cobre_pouco: m('COBRE_POUCO', ACAO.ARQUIVO, ACAO.CONTAR, {
    semConversa: true,
  }),
  ocr: m('OCR', ACAO.ARQUIVO, ACAO.CONTAR),
};
// A foto de um papel não tem "arquivo original": o caminho é outra foto.
const FOTO_ILEGIVEL = m('FOTO_ILEGIVEL', ACAO.FOTO, ACAO.CONTAR);

export const ROTULO_DA_ACAO = {
  [ACAO.CONTAR]: `${S}.ACAO.CONTAR`,
  [ACAO.ARQUIVO]: `${S}.ACAO.ARQUIVO`,
  [ACAO.ENDERECO]: `${S}.ACAO.ENDERECO`,
  [ACAO.LER]: `${S}.ACAO.LER`,
  [ACAO.FOTO]: `${S}.ACAO.FOTO`,
};

const FALTOU = {
  precos: `${S}.FALTOU.PRECOS`,
  pagamento: `${S}.FALTOU.PAGAMENTO`,
  prazos: `${S}.FALTOU.PRAZOS`,
  regras: `${S}.FALTOU.REGRAS`,
  produtos: `${S}.FALTOU.PRODUTOS`,
  horarios: `${S}.FALTOU.HORARIOS`,
  contato: `${S}.FALTOU.CONTATO`,
};

export const TENTANDO_DE_NOVO = `${S}.TENTANDO`;

const motivoDe = fonte => {
  if (
    fonte?.source_type === 'foto' &&
    ['ocr', 'pouco_para_usar'].includes(fonte.motivo)
  ) {
    return FOTO_ILEGIVEL;
  }
  return MOTIVOS[fonte?.motivo] || null;
};

// A nova leitura ainda vai acontecer. Passada a hora sem ela começar (o job se perdeu), vale o texto final, com as
// ações: a tela nunca fica parada em "vou tentar de novo às 15:40". O servidor também não manda a hora vencida.
const agendadaAinda = (fonte, agora) =>
  Boolean(fonte.nova_leitura_em) && new Date(fonte.nova_leitura_em) > agora;

const trocarAcao = (acao, onde) => {
  if (acao === ACAO.CONTAR && !onde.podeContar) return ACAO.ARQUIVO;
  if (acao === ACAO.ENDERECO && !onde.podeCorrigirEndereco) {
    return ACAO.ARQUIVO;
  }
  if (acao === ACAO.LER && !onde.podeReler) return null;
  return acao;
};

// O que a linha (ou o balão da conversa) mostra num material que não deu para ler ou não vai ser usado: chaves de i18n
// do título e do texto, e as ações. null quando o servidor não mandou um motivo conhecido (quem chama mantém o texto
// de antes).
export const problemaDaFonte = (
  fonte,
  {
    podeContar = false,
    podeCorrigirEndereco = false,
    podeReler = false,
    agora = new Date(),
  } = {}
) => {
  const motivo = motivoDe(fonte);
  if (!motivo) return null;
  const onde = { podeContar, podeCorrigirEndereco, podeReler };
  const agendado = Boolean(motivo.agendavel) && agendadaAinda(fonte, agora);
  // Com a nova leitura marcada, o sistema resolve: sem ação principal, só a conversa para quem tem pressa.
  const acoes = (
    agendado ? [ACAO.CONTAR] : [motivo.principal, motivo.secundaria]
  )
    .map(acao => acao && trocarAcao(acao, onde))
    .filter((acao, i, lista) => acao && lista.indexOf(acao) === i)
    // "Mandar outra foto" já é mandar um arquivo: os dois botões fariam a mesma coisa.
    .filter(
      (acao, _, lista) => acao !== ACAO.ARQUIVO || !lista.includes(ACAO.FOTO)
    );
  const parte = agendado ? 'AGENDADO' : 'TEXTO';
  const semConversa = !podeContar && motivo.semConversa ? '_SEM_CONVERSA' : '';
  return {
    titulo: `${S}.${motivo.chave}.TITULO`,
    texto: `${S}.${motivo.chave}.${parte}${semConversa}`,
    acoes,
    agendado,
  };
};

// "Pronto", mas fraco: o Revisor aceitou e disse o que falta (preço, prazos…). Sem a lista, só "Pronto".
export const avisoDaFonte = (fonte, { podeContar = false } = {}) => {
  const itens = (
    fonte?.motivo === 'aceito_com_aviso' ? fonte.review?.faltou || [] : []
  )
    .map(item => FALTOU[item])
    .filter(Boolean);
  if (!itens.length) return null;
  return {
    texto: `${S}.${podeContar ? 'AVISO' : 'AVISO_SEM_CONVERSA'}`,
    itens,
    acao: podeContar ? ACAO.CONTAR : ACAO.ARQUIVO,
  };
};

// A hora da nova leitura no fuso da conta (nunca o do aparelho): "15:40".
export const horaDaNovaLeitura = (fonte, { fuso, idioma }) =>
  fonte?.nova_leitura_em
    ? new Intl.DateTimeFormat(idioma, {
        timeZone: fuso || undefined,
        hour: '2-digit',
        minute: '2-digit',
      }).format(new Date(fonte.nova_leitura_em))
    : '';

// Quanto falta (ms) para a próxima nova leitura sozinha da lista, com uma folga para ela começar; null se não há. Quem
// mostra a lista a relê nessa hora: o material falho não é relido sozinho pela store, e sem isso a tela ficaria parada
// em "vou tentar de novo às 15:40".
const FOLGA_DA_NOVA_LEITURA_MS = 60 * 1000;
export const esperaAteANovaLeitura = (fontes, agora = Date.now()) => {
  const horas = (fontes || [])
    .map(fonte => fonte?.nova_leitura_em && Date.parse(fonte.nova_leitura_em))
    .filter(hora => hora && hora > agora);
  return horas.length
    ? Math.min(...horas) - agora + FOLGA_DA_NOVA_LEITURA_MS
    : null;
};

// O servidor lendo de novo depois de uma falha passageira ("Demorou. Tentando de novo…").
export const tentandoDeNovo = fonte =>
  Boolean(fonte?.metadata?.progresso?.tentativa);
