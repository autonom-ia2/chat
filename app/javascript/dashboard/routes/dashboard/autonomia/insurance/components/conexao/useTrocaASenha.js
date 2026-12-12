import { ref, watch } from 'vue';
import { createSharedComposable } from '@vueuse/core';
import { useFalhaDaConexao } from './useFalhaDaConexao';

// #3703 PR 5 — "Trocou a senha do Aggilizador? Não precisa desconectar": o botão do Desconectar (no corpo) abre a senha
// nova no topo, onde mora a única ação de senha da aba. Vale só com a conexão pronta; quando a tela muda (a senha foi
// mandada e está sendo conferida, ou a conexão caiu), o pedido sai.
// `pedidaPeloEndereco`: a aba abriu com `?acao=senha` (o "Digitar a senha nova" da aba Agente); o formulário da senha,
// ao aparecer, abre já no campo e baixa o pedido. Vale uma vez só.
export const useTrocaASenha = createSharedComposable(() => {
  const aberta = ref(false);
  const pedidaPeloEndereco = ref(false);
  const { tela } = useFalhaDaConexao();
  watch(tela, agora => {
    if (agora !== 'pronta') aberta.value = false;
  });
  return { aberta, pedidaPeloEndereco };
});
