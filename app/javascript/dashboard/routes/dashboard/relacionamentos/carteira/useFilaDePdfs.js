// #4066 — a fila dos PDFs para conferir, na aba Seguros: "Conferir" abre o
// primeiro, na ordem da lista, e "Conferir o próximo" anda até acabar. Quem abre
// um seguro pelo grupo "PDF para conferir" também está na fila; por outro grupo,
// não (o rodapé da gaveta muda, carteira/rodapeDoSeguro.js).
//   lista: o estado da lista (lista/useLista.js)
//   apolice, abrir, fechar: o seguro aberto (carteira/useApoliceNaUrl.js)
import { computed, ref } from 'vue';
import { FILTROS_DE_SEGUROS_VAZIOS } from '../fonte/carteiraFonte';
import { GRUPO_PDF_PARA_CONFERIR } from '../fonte/gruposDeSeguros';

export const useFilaDePdfs = ({ lista, apolice, abrir, fechar }) => {
  const naFila = ref(false);
  // Onde o seguro aberto estava entre os que esperam: resolvido, ele sai da
  // lista, e o próximo é quem ficou no lugar dele.
  const posicao = ref(0);
  // O seguro que virou apólice nova: pode ainda estar na lista por um instante.
  const renovado = ref(null);

  const noGrupo = () => lista.grupo.value === GRUPO_PDF_PARA_CONFERIR;
  const esperando = computed(() =>
    lista.itens.value.filter(seguro => seguro.pdfParaConferir)
  );
  const proximo = computed(() => {
    const outros = esperando.value.filter(
      ({ id }) => id !== apolice.value && id !== renovado.value
    );
    return outros[posicao.value] ?? outros[0] ?? null;
  });

  const abrirNaFila = id => {
    naFila.value = true;
    renovado.value = null;
    posicao.value = esperando.value.findIndex(seguro => seguro.id === id);
    abrir(id);
  };

  // "Conferir", do topo: fala da carteira inteira, então limpa a busca e os
  // filtros. Se outra pessoa já resolveu tudo, relê o topo.
  const conferir = async () => {
    await lista.mudarConsulta({
      grupo: GRUPO_PDF_PARA_CONFERIR,
      busca: '',
      filtros: FILTROS_DE_SEGUROS_VAZIOS,
    });
    if (lista.erro.value || !noGrupo()) return;
    const [primeiro] = esperando.value;
    if (primeiro) abrirNaFila(primeiro.id);
    else lista.atualizar();
  };

  return {
    naFila,
    temProximo: computed(() => Boolean(proximo.value)),
    conferir,
    conferirProximo: () => abrirNaFila(proximo.value.id),
    abrirDaLinha: id => {
      if (noGrupo()) {
        abrirNaFila(id);
        return;
      }
      naFila.value = false;
      abrir(id);
    },
    // A apólice nova entra no lugar da que renovou, sem sair da fila.
    abrirApoliceNova: id => {
      renovado.value = apolice.value;
      abrir(id);
    },
    fechar: () => {
      naFila.value = false;
      fechar();
    },
  };
};
