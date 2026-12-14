// #3669 — "salva na hora" de um valor da parte Depois de 24 horas: guarda o anterior para Desfazer e, se não salvar,
// mantém o que a pessoa escolheu para Tentar de novo. `salvar(valor)` devolve se passou.
import { ref } from 'vue';

export const useSalvarComDesfazer = salvar => {
  const situacao = ref('');
  const anterior = ref(null);
  let pendente = null;

  const enviar = async (valor, depois) => {
    situacao.value = 'salvando';
    pendente = valor;
    const ok = await salvar(valor);
    if (pendente !== valor) return ok;
    situacao.value = ok ? depois : 'erro';
    return ok;
  };

  const mudar = (valor, valorAntes) => {
    if (situacao.value !== 'erro') anterior.value = valorAntes;
    return enviar(valor, 'salvo');
  };
  const tentar = () => enviar(pendente, 'salvo');
  const desfazer = () => enviar(anterior.value, 'desfeito');

  return { situacao, anterior, mudar, tentar, desfazer };
};
