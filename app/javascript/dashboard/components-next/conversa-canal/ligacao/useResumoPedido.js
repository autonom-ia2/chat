import { computed, ref } from 'vue';
import LigacoesWahaAPI from 'dashboard/api/ligacoesWaha';

// #3508 — "Tentar de novo" / "Resumir" o resumo de uma ligação. Logo depois do pedido a tela
// mostra "fazendo"; assim que o servidor manda um estado novo do resumo (cada mudança traz o
// seu `em`), vale o do servidor: se ele voltar a "sem crédito" ou "não deu", o caminho
// (o bloco da chave ou o "Tentar de novo") aparece de novo.
export const useResumoPedido = (callId, gravacao) => {
  const marcaDoServidor = computed(
    () => `${gravacao.value?.resumo}:${gravacao.value?.resumoEm}`
  );
  const marcaAoPedir = ref(null);
  const pedindo = ref(false);
  const pedidoFalhou = ref(false);

  const pedido = computed(
    () =>
      marcaAoPedir.value !== null &&
      marcaAoPedir.value === marcaDoServidor.value
  );

  const pedir = async () => {
    const marca = marcaDoServidor.value;
    pedindo.value = true;
    pedidoFalhou.value = false;
    try {
      await LigacoesWahaAPI.resumir(callId());
      marcaAoPedir.value = marca;
    } catch (erro) {
      // 409: o resumo já está sendo feito (ou ficou pronto); o servidor manda o estado novo.
      if (erro?.response?.status === 409) marcaAoPedir.value = marca;
      else pedidoFalhou.value = true;
    } finally {
      pedindo.value = false;
    }
  };

  return { pedido, pedindo, pedidoFalhou, pedir };
};
