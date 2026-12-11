import { computed, onBeforeUnmount, ref } from 'vue';

// #3669 — escolha (opção, chave, contador) salva na hora, com "Salvo · Desfazer" (decisão 3A do esboço).
// `gravar(valor)` manda para o servidor e devolve uma promessa. `lerAtual()` diz o valor que está salvo agora.
// Várias mudanças seguidas (setas do teclado num grupo de opções, vários toques no contador) viram uma gravação só,
// depois de uma pausa curta. Desfazer volta ao valor de antes da última gravação. Se falhar, o que a pessoa escolheu
// continua na tela: `falhou` liga e `tentar()` grava de novo. Quem chama decide o que fazer com o erro (`aoFalhar`, que
// recebe o erro e o valor que não gravou). `esperando` diz que ainda há escolha na pausa ou na fila: enquanto isso, quem
// chama não troca a tela pelo que está salvo.
export const PAUSA_MS = 700;

export function useSalvarNaHora({ gravar, lerAtual, aoFalhar = () => {} }) {
  // '' | 'salvando' | 'salvo' | 'desfeito'
  const estado = ref('');
  const falhou = ref(false);
  const ocupado = ref(false);
  let anterior;
  let pendente;
  const temPendente = ref(false);
  const naFila = ref(0);
  const esperando = computed(() => temPendente.value || naFila.value > 0);
  let relogio = null;

  const executar = async (valor, depois) => {
    ocupado.value = true;
    falhou.value = false;
    estado.value = 'salvando';
    try {
      await gravar(valor);
      estado.value = depois;
      return true;
    } catch (erro) {
      estado.value = '';
      if (aoFalhar(erro, valor) !== false) falhou.value = true;
      return false;
    } finally {
      ocupado.value = false;
    }
  };

  const comparar = async valor => {
    const antes = lerAtual();
    if (valor === antes) {
      estado.value = '';
      falhou.value = false;
      return;
    }
    if (await executar(valor, 'salvo')) anterior = antes;
  };

  // Uma gravação de cada vez: a seguinte só compara com o salvo depois que a anterior respondeu. Sem a fila, voltar
  // para A enquanto B ainda grava seria descartado (A ainda parecia o salvo) e B ficaria valendo.
  let fila = Promise.resolve();
  const naVez = tarefa => {
    naFila.value += 1;
    fila = fila.then(tarefa).finally(() => {
      naFila.value -= 1;
    });
    return fila;
  };
  const salvar = valor => naVez(() => comparar(valor));

  const mudar = valor => {
    pendente = valor;
    temPendente.value = true;
    // Escolha nova: o "Salvo · Desfazer" da anterior sai, para Desfazer não desfazer outra coisa.
    if (estado.value !== 'salvando') estado.value = '';
    clearTimeout(relogio);
    relogio = setTimeout(() => {
      temPendente.value = false;
      salvar(pendente);
    }, PAUSA_MS);
  };

  const tentar = () => salvar(pendente);

  const desfazer = () => {
    if (esperando.value) return undefined;
    return naVez(async () => {
      const voltar = anterior;
      pendente = voltar;
      if (await executar(voltar, 'desfeito')) anterior = undefined;
    });
  };

  // Ao sair da tela com uma mudança ainda na pausa, ela é gravada: nada se perde.
  onBeforeUnmount(() => {
    clearTimeout(relogio);
    if (temPendente.value) salvar(pendente);
  });

  return { estado, falhou, ocupado, esperando, mudar, tentar, desfazer };
}
