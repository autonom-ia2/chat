import { ref, watch } from 'vue';
import SeusPostsAPI from 'dashboard/api/seusPosts';
import { SESSION_STORAGE_KEYS } from 'dashboard/constants/sessionStorage';
import SessionStorage from 'shared/helpers/sessionStorage';
import comentariosInstagram from '../components/comentarios/comentariosInstagram';
import comentariosFacebook from '../components/comentarios/comentariosFacebook';
import { comPrazo } from './comPrazo';

// Responder a um comentário de dentro de Cuidar dos comentários (#4059), no post (Seus posts) ou no anúncio, e mostrar de novo o que o
// agente escondeu. O que a pessoa escreveu e não mandou fica guardado nesta aba, por comentário: a janela reabre como estava, e a
// resposta sobrevive à ida ao login. `pendente` é a que sai sozinha na volta dele, uma vez só.
const DA_CONEXAO = ['needs_login', 'needs_permission', 'not_connected'];
const NO_ANUNCIO = {
  instagram: comentariosInstagram,
  facebook: comentariosFacebook,
};

// 'caiu', 'apagou', 'sem_permissao', 'recusou' (o servidor respondeu que não saiu) ou 'nao_sei' (sem resposta, ou a rede fora: pode ter saído).
export const falhaDaResposta = error => {
  const { status, data } = error?.response || {};
  if (DA_CONEXAO.includes(data?.error)) return 'caiu';
  if (data?.error === 'comment_not_found') return 'apagou';
  if (status === 403) return 'sem_permissao';
  if (!status || status >= 500 || data?.error === 'meta_unavailable')
    return 'nao_sei';
  return 'recusou';
};

export const useRespostas = alvo => {
  const chave = () =>
    `${SESSION_STORAGE_KEYS.RESPOSTAS_DO_CUIDADO}:${alvo().kind}:${alvo().id}`;
  const guardado = ref({ textos: {}, pendente: null });
  watch(
    chave,
    qual => {
      guardado.value = {
        textos: {},
        pendente: null,
        ...SessionStorage.get(qual),
      };
    },
    { immediate: true }
  );
  const gravar = novo => {
    guardado.value = { ...guardado.value, ...novo };
    SessionStorage.set(chave(), guardado.value);
  };

  const textoDe = id => guardado.value.textos[id] || '';
  const guardar = (id, texto) => {
    const { [id]: _, ...outros } = guardado.value.textos;
    gravar({ textos: texto ? { ...outros, [id]: texto } : outros });
  };
  const deixarPendente = id => gravar({ pendente: id });
  // Só quem tira manda: recarregar a tela não manda de novo.
  const tirarPendente = () => {
    const { pendente } = guardado.value;
    if (pendente) gravar({ pendente: null });
    return pendente;
  };

  const doPost = item => ({
    perfil: alvo().perfil,
    postId: alvo().id,
    commentId: item.id,
  });
  // null quando saiu; senão, a falha.
  const agir = async chamada => {
    try {
      await comPrazo(chamada());
      return null;
    } catch (error) {
      return falhaDaResposta(error);
    }
  };
  const responder = (item, texto) =>
    agir(() =>
      alvo().kind === 'ad'
        ? NO_ANUNCIO[item.network].responder(alvo().id, item.id, texto)
        : SeusPostsAPI.reply({ ...doPost(item), content: texto })
    );
  const mostrarDeNovo = item =>
    agir(() =>
      alvo().kind === 'ad'
        ? NO_ANUNCIO[item.network].ocultar(alvo().id, item.id, false)
        : SeusPostsAPI.hide({ ...doPost(item), hidden: false })
    );

  return {
    textoDe,
    guardar,
    deixarPendente,
    tirarPendente,
    responder,
    mostrarDeNovo,
  };
};
