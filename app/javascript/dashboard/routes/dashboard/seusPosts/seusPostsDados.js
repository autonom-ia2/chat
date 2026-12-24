import { FEATURE_FLAGS } from 'dashboard/featureFlags';

// Seus posts (#2302, F1 #2304): o que GET seus_posts manda (SeusPosts::Leitura, em inglês, como a API) no formato
// que a tela usa. Número que a Meta não mandou continua nulo, nunca 0.

// A Meta leva até 2 dias para mandar os números de um post.
const DIAS_PARA_NUMEROS = 2;
const UM_DIA = 24 * 60 * 60 * 1000;

const ouNulo = valor => (valor === undefined ? null : valor);

// Link de post ou perfil vem da Meta; só o https vira link na tela.
export const linkSeguro = endereco => {
  try {
    return new URL(endereco).protocol === 'https:' ? endereco : null;
  } catch {
    return null;
  }
};

// O que pode incluir anúncio, pelo que o servidor sabe separar (Crm::MetaAds::Organico): no Instagram, vezes,
// pessoas e interações saem sem o anúncio; na Página, só as vezes. Seguidores novos podem ter vindo de anúncio nas
// duas.
const LADOS = {
  instagram: { pessoas: false, interacoes: false, seguidores: true },
  facebook: { pessoas: true, interacoes: true, seguidores: true },
};

const resumoDe = (perfil, rede) => {
  const antes = perfil.previous || {};
  const mensagens = perfil.messages || {};
  return {
    apareceu: ouNulo(perfil.views),
    apareceuAntes: ouNulo(antes.views),
    pessoas: ouNulo(perfil.reach),
    pessoasAntes: ouNulo(antes.reach),
    // No Instagram a Meta não junta quem viu um post e um story: o número é o teto ("até N").
    pessoasAte: rede === 'instagram',
    interacoes: ouNulo(perfil.interactions),
    interacoesAntes: ouNulo(antes.interactions),
    seguidores: ouNulo(perfil.followers),
    seguidoresNovos: ouNulo(perfil.new_followers),
    mensagens: ouNulo(mensagens.count),
    mensagensAntes: ouNulo(mensagens.previous),
    comparado: Boolean(perfil.previous),
    primeiroPeriodo: Boolean(perfil.first_period),
    lados: LADOS[rede],
  };
};

export const postParaTela = (post, rede, agora = Date.now()) => {
  const novoNaMeta =
    agora - new Date(post.created_time).getTime() < DIAS_PARA_NUMEROS * UM_DIA;
  const vezes = ouNulo(post.views);
  return {
    id: post.id,
    rede,
    legenda: post.text || '',
    tipo: post.type || null,
    imagem: post.image_url || null,
    link: linkSeguro(post.permalink),
    publicadoEm: post.created_time,
    apareceu: vezes,
    pessoas: ouNulo(post.reach),
    curtidas: ouNulo(post.likes),
    comentarios: ouNulo(post.comments),
    compartilharam: ouNulo(post.shares),
    salvaram: ouNulo(post.saved),
    cliques: ouNulo(post.clicks),
    // F2 (#2305): os comentários que esperam a conta; nulo quando não se sabe (sem permissão, Meta fora, flag
    // desligada), nunca 0. `esperandoMais`: o post tem mais comentários do que os lidos ("50 ou mais").
    esperando: ouNulo(post.waiting),
    esperandoMais: post.waiting_more === true,
    // boosted nil é "não se sabe" (Instagram): só o true vira "Teve anúncio".
    impulsionado: post.boosted === true,
    // Curtidas e comentários incluem o anúncio quando houve: true ou nil (não se sabe) acendem "pode incluir anúncio";
    // só o false (Página com o recorte em 0) garante que não.
    podeTerAnuncio: post.boosted !== false,
    // Novo: a Meta ainda não mandou as vezes. Depois de 2 dias sem elas, o post fica só com curtidas e comentários.
    novo: vezes === null && novoNaMeta,
    // Até 2 dias, um zero ainda não se compara com o normal (os números da Meta podem atrasar).
    recente: novoNaMeta,
    semInsights: vezes === null && !novoNaMeta,
  };
};

// O perfil escolhido. `nome` vem da lista de perfis (guardado no servidor) ou do próprio perfil quando ele foi lido.
export const perfilParaTela = (perfil, nomeGuardado, agora = Date.now()) => {
  const rede = perfil.network;
  const nomeLido = perfil.username ? `@${perfil.username}` : perfil.name;
  const base = {
    id: perfil.id,
    rede,
    nome: nomeGuardado || nomeLido || null,
    status: perfil.status,
    inboxId: perfil.inbox_id ?? null,
    // Em `needs_permission`: 'login' (venceu, e entrar resolve) ou 'permission' (a Meta não concedeu, #4093).
    motivo:
      perfil.reason || perfil.posts_reason || perfil.waiting_reason || null,
    // A Meta não respondeu agora: estes são os números da última leitura boa.
    antigo: perfil.stale === true,
  };
  if (perfil.status !== 'ok') return base;

  const normal = perfil.normal || {};
  return {
    ...base,
    link: linkSeguro(perfil.link),
    resumo: resumoDe(perfil, rede),
    media: { apareceu: ouNulo(normal.views) },
    // 'ok', 'unavailable' (a Meta falhou só nos posts) ou 'needs_permission' (a leitura dos posts foi recusada): nos
    // dois últimos os números do perfil ficam, e só a grade muda.
    postsStatus: perfil.posts_status,
    // A Meta não respondeu nos posts: a grade é a da última leitura boa.
    postsAntigos: perfil.posts_stale === true,
    // A lista parou no teto de posts lidos: em 90 dias, os mais velhos podem faltar.
    postsCortados: perfil.posts_truncated === true,
    posts: (perfil.posts || []).map(post => postParaTela(post, rede, agora)),
    // F2: 'ok', 'needs_permission' ou 'unavailable'; null com a flag desligada (a lista é a do F1).
    esperandoStatus: perfil.waiting_status || null,
  };
};

// Um comentário do post (F2, #2305), da casca comum dos comentários (Crm::MetaAds::InstagramCommentRows e
// FacebookCommentRows). O estado diz o que aconteceu com ele: escondido, recebeu no privado, respondido pela conta,
// da própria conta ou esperando você. A ordem é a do servidor: a mesma régua do "esperando você" da lista.
const autorDe = autor =>
  autor?.username ? `@${autor.username}` : autor?.name || null;

const estadoDe = comentario => {
  if (comentario.author?.is_page) return 'meu';
  if (comentario.hidden) return 'escondido';
  if (comentario.private_reply) return 'privado';
  if ((comentario.replies || []).some(resposta => resposta.author?.is_page))
    return 'respondido';
  return 'esperando';
};

// #2454 (flag meta_ads_comentarios_ia, o fio conta): o estado de uma resposta de cliente, com a régua da Fonte
// do servidor (a do Resumo). Espera quando está à mostra, com texto, sem privado e sem a conta responder no fio depois
// dela; sem a hora de uma das duas, a resposta da conta conta como depois. Resposta da conta: sem estado (não conta).
const hora = valor => {
  const ms = valor ? Date.parse(valor) : Number.NaN;
  return Number.isNaN(ms) ? null : ms;
};
const contaRespondeuDepois = (resposta, fio) =>
  fio.some(outra => {
    if (!outra.author?.is_page) return false;
    const daConta = hora(outra.created_time);
    const dela = hora(resposta.created_time);
    return daConta === null || dela === null || daConta >= dela;
  });
const estadoDaResposta = (resposta, fio) => {
  if (resposta.author?.is_page) return null;
  if (resposta.hidden) return 'escondido';
  if (resposta.private_reply) return 'privado';
  if (contaRespondeuDepois(resposta, fio)) return 'respondido';
  return resposta.text?.trim() ? 'esperando' : null;
};

export const comentarioParaTela = comentario => ({
  id: comentario.id,
  autor: autorDe(comentario.author),
  texto: comentario.text || '',
  // Comentário só com foto ou figurinha: a tela diz o tipo, em vez de uma linha vazia.
  anexo: comentario.attachment || null,
  quando: comentario.created_time,
  estado: estadoDe(comentario),
  respostas: (comentario.replies || []).map(resposta => ({
    id: resposta.id,
    autor: autorDe(resposta.author),
    texto: resposta.text || '',
    daConta: resposta.author?.is_page === true,
    estado: estadoDaResposta(resposta, comentario.replies || []),
  })),
  pode: {
    responder: comentario.can_reply === true,
    esconder: comentario.can_hide === true,
    apagar: comentario.can_delete === true,
    privado: comentario.can_reply_private === true,
  },
  privadoExpirado: comentario.private_reply_expired === true,
  privado: comentario.private_reply
    ? {
        enviadoEm: comentario.private_reply.sent_at,
        confirmado: comentario.private_reply.confirmed === true,
        conversa: comentario.private_reply.conversation_path || null,
        podeLiberar: comentario.private_reply.can_release === true,
      }
    : null,
});

// Só há um privado que a Meta não confirmou: a pessoa ainda precisa conferir se chegou.
export const faltaConfirmar = comentario =>
  comentario?.estado === 'privado' &&
  !comentario.privado.confirmado &&
  !comentario.respostas.some(({ daConta }) => daConta);

// #2454: as abas da lista do post. Sem o fio (flag desligada), contam só os comentários de primeiro nível, como antes.
// Com ele, contam também as respostas de cliente (as da conta não contam), como o Resumo.
const respostasDeCliente = comentario =>
  comentario.respostas.filter(resposta => !resposta.daConta);

export const contarComentarios = (lista, estados, fio) => {
  const conta = (estado, item) => (item.estado === estado ? 1 : 0);
  const total = { all: lista.length };
  estados.forEach(estado => {
    total[estado] = 0;
  });
  lista.forEach(comentario => {
    const respostas = fio ? respostasDeCliente(comentario) : [];
    total.all += respostas.length;
    estados.forEach(estado => {
      total[estado] +=
        conta(estado, comentario) +
        respostas.reduce((soma, resposta) => soma + conta(estado, resposta), 0);
    });
  });
  return total;
};

// A aba aberta: sem o fio, só os comentários com aquele estado. Com ele, também o comentário de cima de uma resposta
// de cliente com aquele estado; ali ele é contexto (`contexto`: sem o selo dele, que contradiria a aba) e mostra só as
// respostas de cliente da aba, mais as da conta.
export const comentariosDaAba = (lista, estado, fio) => {
  if (!estado) return lista;
  if (!fio) return lista.filter(comentario => comentario.estado === estado);
  return lista.flatMap(comentario => {
    const daAba = respostasDeCliente(comentario).filter(
      resposta => resposta.estado === estado
    );
    if (comentario.estado !== estado && !daAba.length) return [];
    return [
      {
        ...comentario,
        contexto: comentario.estado !== estado,
        respostas: comentario.respostas.filter(
          resposta => resposta.daConta || resposta.estado === estado
        ),
      },
    ];
  });
};

// #2520: o cuidado da IA segue a régua do motor: a flag dele e a dos comentários da rede do perfil ("instagram-12").
const FLAG_DOS_COMENTARIOS = {
  instagram: FEATURE_FLAGS.META_ADS_COMENTARIOS_INSTAGRAM,
  facebook: FEATURE_FLAGS.META_ADS_COMENTARIOS_FACEBOOK,
};
export const flagsDoCuidado = rede =>
  FLAG_DOS_COMENTARIOS[rede]
    ? [FEATURE_FLAGS.META_ADS_COMENTARIOS_IA, FLAG_DOS_COMENTARIOS[rede]]
    : null;
export const redeDoPerfil = perfilId => String(perfilId || '').split('-')[0];
