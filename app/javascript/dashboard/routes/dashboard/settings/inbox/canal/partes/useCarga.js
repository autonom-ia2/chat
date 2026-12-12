import { onBeforeUnmount, onMounted, ref } from 'vue';

// #3669 — carregar o que uma parte mostra. Falhou: tenta de novo sozinha em 10 segundos, e a tela oferece "Carregar
// agora". Falha que não muda sozinha (sem permissão, canal que não existe) não tenta de novo: `parada` diz isso.
export const NOVA_TENTATIVA_MS = 10000;

export function useCarga(buscar) {
  // 'carregando' | 'pronta' | 'falhou'
  const estado = ref('carregando');
  const parada = ref(false);
  let relogio = null;
  let desmontada = false;

  const carregar = async () => {
    clearTimeout(relogio);
    estado.value = 'carregando';
    try {
      await buscar();
      estado.value = 'pronta';
    } catch (erro) {
      const status = erro?.response?.status;
      parada.value = Boolean(status) && status < 500;
      estado.value = 'falhou';
      // A leitura pode falhar depois de a pessoa sair da parte: aí não fica tentando por trás.
      if (!parada.value && !desmontada)
        relogio = setTimeout(carregar, NOVA_TENTATIVA_MS);
    }
  };

  onMounted(carregar);
  onBeforeUnmount(() => {
    desmontada = true;
    clearTimeout(relogio);
  });

  return { estado, parada, carregar };
}
