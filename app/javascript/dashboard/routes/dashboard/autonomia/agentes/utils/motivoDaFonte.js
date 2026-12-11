// #3532 — o motivo estável que o servidor manda em cada material (`fonte.motivo`, Material::Motivo) vira título, texto e
// no máximo duas ações, nas palavras de quem não entende de tecnologia. Cada texto diz a causa, o que isso muda para o
// agente e UM passo. Ações:
//   contar   → leva à conversa (na criação, o campo da conversa; na página, "Mudar {nome}");
//   arquivo  → escolher um arquivo (troca o material, como o "Mandar outro" de antes);
//   endereco → o campo do site já preenchido com o endereço, para corrigir;
//   ler      → ler de novo;
//   foto     → mandar outra foto;
//   ja_contei → #3675, tira o site que não deu para ler depois de a pessoa contar na conversa o que havia nele (sem
//              isso, o site continua "não deu para ler" e o aviso nunca baixa). Não é uma das duas ações: vem à parte
//              (`jaContei`), só no site que oferece "Contar na conversa", e quem mostra confirma antes de tirar;
//   credito  → abre a cobrança da OpenAI (a chave da conta ficou sem crédito, #3202), só para quem cuida da chave
//              (`podeColocarCredito`); os outros leem o passo de avisar o administrador da conta.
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
  CREDITO: 'credito',
  JA_CONTEI: 'ja_contei',
};

// #3202 — onde se põe crédito na chave da OpenAI. Um só destino: a conversa da criação (EtapaConte) usa este também.
export const COBRANCA_DA_OPENAI =
  'https://platform.openai.com/settings/organization/billing/overview';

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
  // Onde o endereço não se corrige ali (o balão da conversa), o texto leva à Base, que corrige.
  site_nao_existe: m('SITE_NAO_EXISTE', ACAO.ENDERECO, ACAO.ARQUIVO, {
    semEndereco: true,
  }),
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
  // Word, planilha, texto… que veio sem nada escrito: não é foto escura.
  arquivo_vazio: m('ARQUIVO_VAZIO', ACAO.ARQUIVO, ACAO.CONTAR, {
    semConversa: true,
  }),
  // #3541 — num endereço (página enorme ou o PDF de um link), contar o que importa vem antes de recortar o arquivo.
  // #3540 — no arquivo também: quem não sabe cortar um PDF conta o que importa; onde não há conversa, manda outro arquivo.
  grande_demais: m('GRANDE_DEMAIS', ACAO.CONTAR, ACAO.ARQUIVO, {
    textoDeSite: true,
    semConversa: true,
  }),
  arquivo_estragado: m('ARQUIVO_ESTRAGADO', ACAO.ARQUIVO),
  // #3542 — o PDF com senha: uma cópia sem senha resolve; quem não tem a senha conta o que tem nele.
  pdf_protegido: m('PDF_PROTEGIDO', ACAO.ARQUIVO, ACAO.CONTAR, {
    semConversa: true,
  }),
  erro_nosso: m('ERRO_NOSSO', ACAO.CONTAR, ACAO.LER, {
    agendavel: true,
    semConversa: true,
  }),
  // Releitura de um material já aceito que falhou: o agente segue com a versão anterior, nada sumiu.
  // `emUso`: o material continua valendo, e "Já contei, pode tirar este site" tiraria o que funciona.
  ficou_a_anterior: m('FICOU_A_ANTERIOR', ACAO.LER, ACAO.CONTAR, {
    semConversa: true,
    emUso: true,
  }),
  // A conferência não terminou (a IA não respondeu): o servidor confere de novo sozinho uma vez (`nova_leitura_em`).
  revisao_incompleta: m('REVISAO_INCOMPLETA', ACAO.LER, ACAO.CONTAR, {
    agendavel: true,
    semConversa: true,
    textoSemReler: ['_SEM_CONVERSA'],
  }),
  // A chave da OpenAI da conta ficou sem crédito: pôr crédito e ler de novo (onde não se relê, mandar de novo).
  ia_sem_credito: m('IA_SEM_CREDITO', ACAO.CREDITO, ACAO.LER, {
    semReler: ACAO.ARQUIVO,
    textoSemReler: ['', '_AVISAR'],
    avisarSemCredito: true,
  }),
  pouco_para_usar: m('POUCO_PARA_USAR', ACAO.ARQUIVO, ACAO.CONTAR, {
    textoDeSite: true,
  }),
  // Legível, mas fala pouco: material da Lia ou de um contratado revisado antes do #3579 (regra antiga, até ser relido).
  cobre_pouco: m('COBRE_POUCO', ACAO.ARQUIVO, ACAO.CONTAR, {
    semConversa: true,
  }),
  ocr: m('OCR', ACAO.ARQUIVO, ACAO.CONTAR),
};
// A foto de um papel não tem "arquivo original": o caminho é outra foto.
const FOTO_ILEGIVEL = m('FOTO_ILEGIVEL', ACAO.FOTO, ACAO.CONTAR);
// A foto que não abriu (não é imagem, animada, grande demais): outra foto, não "salvar como PDF".
const FOTO_ESTRAGADA = m('FOTO_ESTRAGADA', ACAO.FOTO, ACAO.CONTAR);

export const ROTULO_DA_ACAO = {
  [ACAO.CONTAR]: `${S}.ACAO.CONTAR`,
  [ACAO.ARQUIVO]: `${S}.ACAO.ARQUIVO`,
  [ACAO.ENDERECO]: `${S}.ACAO.ENDERECO`,
  [ACAO.LER]: `${S}.ACAO.LER`,
  [ACAO.FOTO]: `${S}.ACAO.FOTO`,
  [ACAO.JA_CONTEI]: `${S}.ACAO.JA_CONTEI`,
  // O mesmo texto do botão da conversa da criação (#3202).
  [ACAO.CREDITO]: 'AGENTS.JORNADA.CRIAR.CONTE.SEM_CREDITO_LINK',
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
  if (fonte?.source_type === 'foto') {
    if (['ocr', 'pouco_para_usar'].includes(fonte.motivo)) return FOTO_ILEGIVEL;
    if (fonte.motivo === 'arquivo_estragado') return FOTO_ESTRAGADA;
  }
  return MOTIVOS[fonte?.motivo] || null;
};

// A nova leitura ainda vai acontecer. Passada a hora sem ela começar (o job se perdeu), vale o texto final, com as
// ações: a tela nunca fica parada em "vou tentar de novo às 15:40". O servidor também não manda a hora vencida.
const agendadaAinda = (fonte, agora) =>
  Boolean(fonte.nova_leitura_em) && new Date(fonte.nova_leitura_em) > agora;

const trocarAcao = (acao, onde, motivo) => {
  if (acao === ACAO.CONTAR && !onde.podeContar) return ACAO.ARQUIVO;
  if (acao === ACAO.ENDERECO && !onde.podeCorrigirEndereco) {
    return ACAO.ARQUIVO;
  }
  if (acao === ACAO.LER && !onde.podeReler) return motivo.semReler || null;
  if (acao === ACAO.CREDITO && !onde.podeColocarCredito) return null;
  return acao;
};

// A variante do texto: a do site (o site não tem "arquivo original"), a de onde o endereço não se corrige ali e a de
// onde não há conversa. `textoSemReler`: as variantes cujo texto manda tocar em "Ler de novo" e que têm a versão
// _SEM_RELER para onde esse botão não existe.
const varianteBase = (
  fonte,
  motivo,
  { podeContar, podeCorrigirEndereco, podeColocarCredito }
) => {
  if (motivo.avisarSemCredito && !podeColocarCredito) return '_AVISAR';
  if (motivo.textoDeSite && fonte.source_type === 'link') {
    return podeContar ? '_SITE' : '_SITE_SEM_CONVERSA';
  }
  if (motivo.semEndereco && !podeCorrigirEndereco) return '_SEM_ENDERECO';
  return !podeContar && motivo.semConversa ? '_SEM_CONVERSA' : '';
};
const variante = (fonte, motivo, onde, parte) => {
  const base = varianteBase(fonte, motivo, onde);
  const semReler =
    parte === 'TEXTO' &&
    !onde.podeReler &&
    (motivo.textoSemReler || []).includes(base);
  return semReler ? `${base}_SEM_RELER` : base;
};

// `acoesDeSite`: os botões quando o material é um endereço, se forem outros que os do arquivo.
const acoesDoMotivo = (fonte, motivo) =>
  motivo.acoesDeSite && fonte.source_type === 'link'
    ? motivo.acoesDeSite
    : [motivo.principal, motivo.secundaria];

// O que a linha (ou o balão da conversa) mostra num material que não deu para ler ou não vai ser usado: chaves de i18n
// do título e do texto, e as ações. null quando o servidor não mandou um motivo conhecido (quem chama mantém o texto
// de antes).
// #3540 — o rótulo do "Já contei": tira o site, ou o arquivo grande demais que nunca foi lido.
export const rotuloDoJaContei = fonte =>
  fonte?.source_type === 'link'
    ? ROTULO_DA_ACAO[ACAO.JA_CONTEI]
    : `${S}.ACAO.JA_CONTEI_ARQUIVO`;

export const problemaDaFonte = (
  fonte,
  {
    podeContar = false,
    podeCorrigirEndereco = false,
    podeReler = false,
    podeColocarCredito = false,
    agora = new Date(),
  } = {}
) => {
  const motivo = motivoDe(fonte);
  if (!motivo) return null;
  const onde = {
    podeContar,
    podeCorrigirEndereco,
    podeReler,
    podeColocarCredito,
  };
  const agendado = Boolean(motivo.agendavel) && agendadaAinda(fonte, agora);
  // Com a nova leitura marcada, o sistema resolve: sem ação principal, só a conversa para quem tem pressa.
  const acoes = (agendado ? [ACAO.CONTAR] : acoesDoMotivo(fonte, motivo))
    .map(acao => acao && trocarAcao(acao, onde, motivo))
    .filter((acao, i, lista) => acao && lista.indexOf(acao) === i)
    // "Mandar outra foto" já é mandar um arquivo: os dois botões fariam a mesma coisa.
    .filter(
      (acao, _, lista) => acao !== ACAO.ARQUIVO || !lista.includes(ACAO.FOTO)
    );
  const parte = agendado ? 'AGENDADO' : 'TEXTO';
  // #3540 — também o arquivo grande demais: contou na conversa, tira o arquivo que nunca foi lido.
  const doSite = fonte.source_type === 'link';
  return {
    titulo: `${S}.${motivo.chave}.TITULO`,
    texto: `${S}.${motivo.chave}.${parte}${variante(fonte, motivo, onde, parte)}`,
    acoes,
    agendado,
    jaContei:
      (doSite || motivo.chave === 'GRANDE_DEMAIS') &&
      !motivo.emUso &&
      !agendado &&
      acoes.includes(ACAO.CONTAR),
  };
};

// "Pronto", mas fraco: o Revisor aceitou e disse o que falta (preço, prazos…). Sem a lista, só "Pronto".
// `mantido`: material que nós cuidamos (o oficial do contratado). Diz o que falta e quem cuida, sem pedir à pessoa um
// arquivo que ela não tem como mandar (#3579).
export const avisoDaFonte = (
  fonte,
  { podeContar = false, mantido = false } = {}
) => {
  const itens = (
    fonte?.motivo === 'aceito_com_aviso' ? fonte.review?.faltou || [] : []
  )
    .map(item => FALTOU[item])
    .filter(Boolean);
  if (!itens.length) return null;
  if (mantido) return { texto: `${S}.AVISO_MANTIDO`, itens, acao: null };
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
// em "vou tentar de novo às 15:40". #3543 — vale também a nova tentativa das páginas de um site que não abriram
// (`metadata.site.nova_tentativa_em`, utils/siteLido.js): o site está pronto e a store não o relê.
const FOLGA_DA_NOVA_LEITURA_MS = 60 * 1000;
export const esperaAteANovaLeitura = (fontes, agora = Date.now()) => {
  const horas = (fontes || [])
    .flatMap(fonte => [
      fonte?.nova_leitura_em,
      fonte?.metadata?.site?.nova_tentativa_em,
    ])
    .map(quando => quando && Date.parse(quando))
    .filter(hora => hora && hora > agora);
  return horas.length
    ? Math.min(...horas) - agora + FOLGA_DA_NOVA_LEITURA_MS
    : null;
};

// O servidor lendo de novo depois de uma falha passageira ("Demorou. Tentando de novo…").
export const tentandoDeNovo = fonte =>
  Boolean(fonte?.metadata?.progresso?.tentativa);
