// Anúncios da Meta (#2196): comentários do anúncio no Instagram. Adaptador da aba Instagram da casca comum
// (MetaAdsComments.vue), na forma combinada com a aba Facebook (#2197), sempre com o anúncio primeiro:
//   listar(adId) -> { status, account, permalink_url, comments, total, next_cursor }, mais(adId, cursor),
//   responder(adId, id, texto), ocultar(adId, id, bool), apagar(adId, id), privado(adId, id, texto), liberar(adId, id)
//   entrar() e avisoDeLiberar(leitura, adId).
// `status`: `ready`; `needs_login` (o Instagram está conectado sem ler os comentários: `reason` diz se o login venceu ou se
// a Meta ainda não concedeu a permissão, e a casca mostra o aviso de liberar com `avisoDeLiberar`, #4093); `not_connected`
// (o anúncio sai num Instagram que não está conectado ao Chat2You); `no_post` (o anúncio não aparece no Instagram).
//
// Tudo vem do servidor (Crm::MetaAds::InstagramComments), que lê a Meta ao vivo e só age em comentário da mídia do
// anúncio. Erro da Meta ou de regra rejeita a promessa: a casca avisa e não tira nada da tela.
//
// Responder no privado (Private Reply): uma mensagem só, até 7 dias depois do comentário, vai para o Direct da pessoa
// e vira conversa na caixa do Instagram. `private_reply` traz quando foi e o caminho da conversa.
import CrmMetaAdsConnectionAPI from 'dashboard/api/crmMetaAdsConnection';

const corpo = async request => (await request).data;

export const listar = adId =>
  corpo(CrmMetaAdsConnectionAPI.instagramComments(adId));

export const mais = (adId, cursor) =>
  corpo(CrmMetaAdsConnectionAPI.instagramComments(adId, cursor));

// No Instagram a resposta também fica num nível só: responder a uma resposta vai para o comentário de cima.
export const responder = (adId, id, texto) =>
  corpo(CrmMetaAdsConnectionAPI.replyInstagramComment(adId, id, texto));

export const ocultar = (adId, id, hidden) =>
  corpo(CrmMetaAdsConnectionAPI.hideInstagramComment(adId, id, hidden));

// Irreversível: some do Instagram. A casca confirma antes de chamar.
export const apagar = (adId, id) =>
  corpo(CrmMetaAdsConnectionAPI.deleteInstagramComment(adId, id));

export const privado = (adId, id, texto) =>
  corpo(CrmMetaAdsConnectionAPI.privateReplyInstagramComment(adId, id, texto));

// "Não foi enviado": a pessoa conferiu no Direct que o privado sem confirmação não chegou; o botão volta.
export const liberar = (adId, id) =>
  corpo(CrmMetaAdsConnectionAPI.releaseInstagramPrivateReply(adId, id));

const contaAtual = () => window.location.pathname.split('/campaigns')[0];

// Sem o Instagram do anúncio conectado: a tela de conectar uma caixa do Instagram (inbox_manage, #2358).
export const entrar = async () =>
  window.location.assign(`${contaAtual()}/settings/inboxes/new/instagram`);

// Conectado, mas sem ler os comentários (#4093): as props de FaltaLiberarInstagram. Quem entra no Instagram por ele volta
// a este anúncio; o servidor decide as permissões pelo `purpose`.
export const avisoDeLiberar = (leitura, adId) =>
  leitura?.status === 'needs_login'
    ? {
        caixaId: leitura.inbox_id,
        perfil: leitura.account?.username || '',
        motivo: leitura.reason || undefined,
        volta: {
          purpose: 'meta_ads_comentarios_instagram',
          ad_id: String(adId),
        },
      }
    : null;

export default {
  listar,
  mais,
  responder,
  ocultar,
  apagar,
  privado,
  liberar,
  entrar,
  avisoDeLiberar,
};
