// #4146 — a gaveta abriu um seguro cujo pagamento está sendo lido na apólice
// (`lendoPagamento`): pergunta de novo até ele chegar, e troca só o pagamento e o
// corretor. O resto do seguro, que a pessoa pode estar corrigindo, não é tocado.
// Se não chega no prazo, a linha de espera some e a gaveta fica como era.
// `chegou`: o pagamento entrou na tela sem a pessoa pedir (o leitor de tela diz).
import { computed, onScopeDispose, ref, watch } from 'vue';

export const DE_QUANTO_EM_QUANTO = 10000;
// Dez minutos: até aí o servidor diz que está lendo (Carteira::Coberturas::NA_HORA).
export const VOLTAS = 60;

export const usePagamentoEmLeitura = (fonte, id, seguro) => {
  let relogio = null;
  const chegou = ref(false);
  const parar = () => clearTimeout(relogio);
  const esperando = computed(() => {
    const { id: aberto, lendoPagamento } = seguro.value ?? {};
    return lendoPagamento && aberto === id.value ? aberto : null;
  });

  const guardar = ({ pagamento = null, corretorNaApolice = null } = {}) => {
    seguro.value = {
      ...seguro.value,
      pagamento,
      corretorNaApolice,
      lendoPagamento: false,
    };
    chegou.value = Boolean(pagamento);
  };

  const conferir = async (alvo, volta) => {
    // Sem resposta agora: a próxima volta pergunta de novo.
    const lido = await fonte.seguro(alvo).catch(() => null);
    if (esperando.value !== alvo) return;
    if (lido && !lido.lendoPagamento) guardar(lido);
    else if (volta >= VOLTAS) guardar();
    else {
      relogio = setTimeout(conferir, DE_QUANTO_EM_QUANTO, alvo, volta + 1);
    }
  };

  watch(esperando, alvo => {
    parar();
    if (alvo) relogio = setTimeout(conferir, DE_QUANTO_EM_QUANTO, alvo, 1);
  });
  watch(id, () => {
    chegou.value = false;
  });
  onScopeDispose(parar);

  return { chegou };
};
