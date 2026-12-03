import { ref, toValue } from 'vue';
import SeusPostsAPI from 'dashboard/api/seusPosts';

// Quem acabou de publicar acha o post na hora (#3317). A lista guardada aparece primeiro; depois a tela procura os posts
// novos na Meta sozinha (`procurarSozinha`), e o botão Atualizar (`atualizar`) procura de novo. O servidor segura as
// repetições (SeusPosts::Leitura::RELEITURA). `dados`: a resposta de GET seus_posts que está na tela; só muda com uma
// lista lida agora, então a falha não tira nada da tela.
// `resultado`: null, { tipo: 'lendo' }, { tipo: 'achou', quantos }, { tipo: 'nada' } ou { tipo: 'falhou' }.
export function useAtualizarPosts({ dados, days }) {
  const atualizando = ref(false);
  const resultado = ref(null);
  let ultima = 0;

  // A tela vai ler outra lista (perfil ou período): o que estava sendo procurado não vale mais.
  const esquecer = () => {
    ultima += 1;
    atualizando.value = false;
    resultado.value = null;
  };

  const procurar = async () => {
    ultima += 1;
    const minha = ultima;
    const { id, posts } = dados.value.perfil;
    atualizando.value = true;
    let achado;
    try {
      const { data } = await SeusPostsAPI.get({
        perfil: id,
        days: toValue(days),
        atualizar: true,
      });
      const lido = data.perfil;
      // Lista que não foi lida agora (a Meta falhou, ou outra busca ainda está em andamento) não diz se há post novo.
      if (
        lido?.posts_status !== 'ok' ||
        lido.posts_stale ||
        !lido.posts_recent
      ) {
        achado = { tipo: 'falhou' };
      } else {
        const antes = new Set(posts.map(post => post.id));
        const quantos = lido.posts.filter(post => !antes.has(post.id)).length;
        achado = { tipo: quantos ? 'achou' : 'nada', quantos };
        if (minha === ultima) dados.value = data;
      }
    } catch {
      achado = { tipo: 'falhou' };
    }
    if (minha !== ultima) return null;
    atualizando.value = false;
    return achado;
  };

  const atualizar = async () => {
    if (atualizando.value) return;
    resultado.value = { tipo: 'lendo' };
    const achado = await procurar();
    if (achado) resultado.value = achado;
  };

  // Ao abrir a tela, se a lista não acabou de ser lida nem a Meta acabou de falhar. Sem post novo, não diz nada: ninguém
  // pediu.
  const procurarSozinha = async () => {
    const perfil = dados.value?.perfil;
    if (perfil?.posts_status !== 'ok') return;
    if (perfil.posts_recent || perfil.posts_stale) return;
    const achado = await procurar();
    if (achado && achado.tipo !== 'nada') resultado.value = achado;
  };

  return { atualizando, resultado, esquecer, atualizar, procurarSozinha };
}
