import { useRoute, useRouter } from 'vue-router';

// A saída de socorro da aba Conexão: leva à central de ajuda da conta. O mesmo destino no topo, no corpo e na
// senha recusada, para "Pedir ajuda ao suporte" nunca levar a lugares diferentes.
export const usePedirAjuda = () => {
  const route = useRoute();
  const router = useRouter();
  return () =>
    router.push({
      name: 'central_de_ajuda',
      params: { accountId: route.params.accountId },
    });
};
