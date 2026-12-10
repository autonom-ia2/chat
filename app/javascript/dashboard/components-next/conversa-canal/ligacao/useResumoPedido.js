import { computed, ref, watch } from 'vue';
import LigacoesWahaAPI from 'dashboard/api/ligacoesWaha';

// #3508 — "Tentar de novo" / "Resumir" o resumo de uma ligação. Logo depois do pedido a tela
// mostra "fazendo"; assim que o servidor manda um estado novo do resumo, vale o do servidor:
// se ele voltar a "sem crédito" ou "não deu", o caminho (o bloco da chave ou o "Tentar de
// novo") aparece de novo.
// #3606: o "fazendo" da tela só liga se nenhum estado do servidor chegou durante o pedido, e
// apaga no primeiro que chegar depois. A marca do estado (estado e segundo) pode se repetir,
// como no "sem crédito" que volta no mesmo segundo, e não pode reacender o "fazendo" e esconder
// o botão.
// `tentou`: o servidor aceitou um pedido desta tela. Se o resumo voltar a "não deu" ou "sem crédito", a tela diz que
// tentou de novo e ainda não deu, em vez de repetir a mesma frase (parece que o botão não funciona).
export const useResumoPedido = (callId, gravacao) => {
  const marcaDoServidor = computed(
    () => `${gravacao.value?.resumo}:${gravacao.value?.resumoEm}`
  );
  const pedido = ref(false);
  const pedindo = ref(false);
  const pedidoFalhou = ref(false);
  const tentou = ref(false);
  let atualizacoes = 0;

  watch(
    marcaDoServidor,
    () => {
      atualizacoes += 1;
      pedido.value = false;
    },
    { flush: 'sync' }
  );

  const pedir = async () => {
    const antes = atualizacoes;
    pedindo.value = true;
    pedidoFalhou.value = false;
    try {
      await LigacoesWahaAPI.resumir(callId());
      pedido.value = atualizacoes === antes;
      tentou.value = true;
    } catch (erro) {
      // 409: o resumo já está sendo feito (ou ficou pronto); o servidor manda o estado novo.
      if (erro?.response?.status === 409) pedido.value = atualizacoes === antes;
      else pedidoFalhou.value = true;
    } finally {
      pedindo.value = false;
    }
  };

  return { pedido, pedindo, pedidoFalhou, tentou, pedir };
};
