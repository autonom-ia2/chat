// Login único (#2338): o que já funciona depois de entrar uma vez com o Facebook. Cada recurso precisa da conta de
// anúncios (sempre ligada aqui), da Página ou do Instagram dela, e de uma permissão que a pessoa pode ter desmarcado
// na janela da Meta. Ordem: o que mais se usa primeiro, e por
// último os comentários do Instagram, que ainda dependem da liberação.
const RECURSOS = [
  { chave: 'SPEND', precisa: null, permissao: 'ads_read' },
  { chave: 'CREATE', precisa: 'page', permissao: 'ads_management' },
  {
    chave: 'COMMENTS_FACEBOOK',
    precisa: 'page',
    permissao: 'pages_manage_engagement',
  },
  {
    chave: 'MESSAGES_FACEBOOK',
    precisa: 'page',
    permissao: 'pages_messaging',
  },
  { chave: 'FORMS', precisa: 'page', permissao: 'leads_retrieval' },
  { chave: 'POSTS', precisa: 'page', permissao: 'read_insights' },
  {
    chave: 'MESSAGES_INSTAGRAM',
    precisa: 'instagram',
    permissao: 'instagram_manage_messages',
  },
  {
    chave: 'COMMENTS_INSTAGRAM',
    precisa: 'instagram',
    permissao: 'instagram_manage_comments',
  },
];

// page: a Página escolhida (com `instagram` ou null), ou null. granted/declined: o que a Meta concedeu e o que a
// pessoa desmarcou. Recurso da Página cuja permissão não está em nenhuma das duas a configuração do login não pede:
// sai da lista, para não prometer o que este login não liga. Sem a lista de concedidas (a Meta não respondeu), mostra
// tudo. O Instagram fica sempre: ele se liga por um toque à parte.
// falta: null (funciona), 'PAGE', 'INSTAGRAM', 'INSTAGRAM_TAP', 'PERMISSION' (a pessoa desmarcou) ou 'RELEASE' (a Meta
// ainda não concedeu os comentários do Instagram, e quem libera é a nossa equipe, #4093).
// pelaPagina (#2406, flag instagram_login_unico): o Instagram da Página liga por este mesmo login. Depois de ligado
// (agora, ou antes: `page.instagram.linked`), conta como os recursos da Página.
// `page.instagram.linked_by_instagram` (#4093): já chega pelo login do Instagram. As mensagens funcionam; dos comentários,
// este login não sabe, e a linha sai: a tela só diz o que sabe. Vale também sem a lista de permissões.
const pedidoNoLogin = ({ precisa, permissao }, granted, declined) =>
  precisa === 'instagram' ||
  !granted.length ||
  granted.includes(permissao) ||
  declined.includes(permissao);

const faltaDaMensagem = (page, { pelaPagina, instagramLigado, declined }) => {
  if (page.instagram.linked_by_instagram) return null;
  if (!pelaPagina || !(instagramLigado || page.instagram.linked))
    return 'INSTAGRAM_TAP';
  return declined.includes('instagram_manage_messages') ? 'PERMISSION' : null;
};

const faltaDoComentario = (page, opcoes) => {
  const { granted, declined, pelaPagina, instagramLigado } = opcoes;
  if (!pelaPagina) return 'INSTAGRAM_TAP';
  const recusou = declined.includes('instagram_manage_comments');
  if (!granted.includes('instagram_manage_comments') && !recusou)
    return 'RELEASE';
  if (!(instagramLigado || page.instagram.linked)) return 'INSTAGRAM_TAP';
  return recusou ? 'PERMISSION' : null;
};

const naoSabeDosComentarios = ({ chave }, page, opcoes) =>
  chave === 'COMMENTS_INSTAGRAM' &&
  Boolean(page?.instagram) &&
  (page.instagram.linked_by_instagram ||
    (opcoes.pelaPagina && !opcoes.granted.length && !opcoes.declined.length));

const faltaDe = ({ chave, precisa, permissao }, page, opcoes) => {
  if (precisa && !page) return 'PAGE';
  if (precisa === 'instagram') {
    if (!page.instagram) return 'INSTAGRAM';
    return chave === 'COMMENTS_INSTAGRAM'
      ? faltaDoComentario(page, opcoes)
      : faltaDaMensagem(page, opcoes);
  }
  return opcoes.declined.includes(permissao) ? 'PERMISSION' : null;
};

export const recursosDoLogin = ({
  page,
  granted = [],
  declined = [],
  pelaPagina = false,
  instagramLigado = false,
}) => {
  const opcoes = { granted, declined, pelaPagina, instagramLigado };
  return RECURSOS.filter(
    recurso =>
      pedidoNoLogin(recurso, granted, declined) &&
      !naoSabeDosComentarios(recurso, page, opcoes)
  ).map(recurso => ({
    chave: recurso.chave,
    falta: faltaDe(recurso, page, opcoes),
  }));
};
