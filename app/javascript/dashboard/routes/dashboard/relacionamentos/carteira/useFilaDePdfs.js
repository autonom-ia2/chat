// #4066 — a fila dos PDFs para conferir, na aba Seguros: "Conferir" abre o
// primeiro, na ordem da lista, e "Conferir o próximo" anda até acabar: cada
// seguro é oferecido uma vez, resolvido ou não. "Conferir" e abrir pela linha
// começam outra passada. Quem abre um seguro pelo grupo "PDF para conferir"
// também está na fila; por outro grupo, não (o rodapé da gaveta muda,
// carteira/rodapeDoSeguro.js).
//   lista: o estado da lista (lista/useLista.js)
//   abrir, fechar: o seguro aberto (carteira/useApoliceNaUrl.js)
import { computed, ref } from 'vue';
import { FILTROS_DE_SEGUROS_VAZIOS } from '../fonte/carteiraFonte';
import { GRUPO_PDF_PARA_CONFERIR } from '../fonte/gruposDeSeguros';

export const useFilaDePdfs = ({ lista, abrir, fechar }) => {
  const naFila = ref(false);
  // Os que já abriram nesta passada, e os que estavam acima do aberto na lista:
  // resolvido, ele sai dela, e a conta por posição se perderia.
  const vistos = ref([]);
  const acima = ref([]);

  const noGrupo = () => lista.grupo.value === GRUPO_PDF_PARA_CONFERIR;
  const esperando = computed(() =>
    lista.itens.value.filter(seguro => seguro.pdfParaConferir)
  );
  const faltam = computed(() =>
    esperando.value.filter(({ id }) => !vistos.value.includes(id))
  );
  // Primeiro os de baixo, depois os de cima.
  const proximo = computed(
    () =>
      faltam.value.find(({ id }) => !acima.value.includes(id)) ??
      faltam.value[0] ??
      null
  );

  // Reler a lista depois de um toque e trazer a página seguinte, uma leitura de
  // cada vez: as duas juntas pulariam quem mudou de página.
  let leitura = Promise.resolve();
  const emOrdem = ler => {
    leitura = leitura.then(ler);
    return leitura;
  };
  const atualizar = () => emOrdem(() => lista.atualizar());
  const mostrarMais = () => emOrdem(() => lista.mostrarMais());
  // Quem espera pode não estar na página à vista: a seguinte chega antes de a
  // fila acabar.
  const precisaDeMais = () =>
    naFila.value && faltam.value.length <= 1 && lista.temMais.value;
  const trazerMais = () =>
    emOrdem(() => (precisaDeMais() ? lista.mostrarMais() : null));

  const abrirNaFila = id => {
    const ids = esperando.value.map(seguro => seguro.id);
    acima.value = ids.slice(0, Math.max(ids.indexOf(id), 0));
    vistos.value = [...vistos.value, id];
    naFila.value = true;
    abrir(id);
    trazerMais();
  };
  const comecar = id => {
    vistos.value = [];
    abrirNaFila(id);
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
    if (primeiro) comecar(primeiro.id);
    else atualizar();
  };

  return {
    naFila,
    temProximo: computed(() => Boolean(proximo.value)),
    atualizar,
    mostrarMais,
    conferir,
    conferirProximo: () => abrirNaFila(proximo.value.id),
    abrirDaLinha: id => {
      if (noGrupo()) {
        comecar(id);
        return;
      }
      naFila.value = false;
      abrir(id);
    },
    // A apólice nova entra no lugar da que renovou, sem sair da fila.
    abrirApoliceNova: abrir,
    fechar: () => {
      naFila.value = false;
      fechar();
    },
  };
};
