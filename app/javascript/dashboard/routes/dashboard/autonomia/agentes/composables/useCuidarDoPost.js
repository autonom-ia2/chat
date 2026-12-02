import { useRouter } from 'vue-router';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import { computed } from 'vue';
import { useAgentesDoPost } from './useAgentesDoPost';

// #3306 — de Agentes para o post ou anúncio escolhido em "Qual post?": com um agente que só responde comentários, abre o
// cuidado com ele escolhido; sem nenhum, abre a criação dele, que volta ao cuidado. O post que ainda não tem cuidado chega
// com "Respondo no comentário" marcado; o que já tem fica com as marcas que o dono salvou.
// `alvo`: { id, perfil } do post, ou { id } do anúncio.
const SO_NO_COMENTARIO = 'comment';

export function useCuidarDoPost() {
  const router = useRouter();
  const doPost = useAgentesDoPost();
  const mudaPosts = usePermissionGranted('posts_manage');
  const mudaAnuncios = usePermissionGranted('meta_ads_manage');
  const comPosts = computed(() => doPost.comPosts.value && mudaPosts.value);
  const comAnuncios = computed(
    () => doPost.comAnuncios.value && mudaAnuncios.value
  );

  const enderecoDoCuidado = ({ id, perfil }, agenteId) => {
    const cuidado = doPost.cuidados.value.some(item => item.target_id === id);
    return {
      name: perfil ? 'seus_posts_cuidar' : 'campaigns_meta_ads_cuidar',
      params: perfil ? { postId: id } : { adId: id },
      query: {
        ...(perfil ? { perfil } : {}),
        de: 'agentes',
        ...(cuidado ? {} : { modos: SO_NO_COMENTARIO }),
        ...(agenteId ? { agente: agenteId, novo: 1 } : {}),
      },
    };
  };

  const cuidarCom = (agenteId, alvo) =>
    router.push(enderecoDoCuidado(alvo, agenteId));

  const criarPara = alvo =>
    router.push({
      name: 'autonomia_agents_builder',
      query: {
        comentarios: alvo.id,
        ...(alvo.perfil ? { perfil: alvo.perfil } : {}),
        volta: router.resolve(enderecoDoCuidado(alvo)).fullPath,
      },
    });

  return {
    comPosts,
    comAnuncios,
    lerCuidados: doPost.carregar,
    cuidarCom,
    criarPara,
  };
}
