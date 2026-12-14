// #3669 — cada cartão de "No seu site" salva só os próprios campos (auditoria A25): mandar o formulário inteiro desfaria o
// que outra parte acabou de salvar. A escolha (chave, cor, opção) salva na hora e oferece "Desfazer"; o texto salva no
// botão do cartão. Se não salvou, o que a pessoa mudou continua na tela, com "Tentar de novo".
import { ref } from 'vue';
import { useStore } from 'vuex';

// '' | 'salvando' | 'salvo' | 'desfeito' | 'erro'
// Um pedido por vez, na ordem em que a pessoa tocou: duas chaves seguidas não chegam trocadas ao servidor, e o
// Desfazer e o "Tentar de novo" ficam com o último toque.
export const useSalvarNoCanal = idDoCanal => {
  const store = useStore();
  const estado = ref('');
  // Falhas seguidas: da segunda em diante, a tela oferece ajuda da equipe.
  const falhas = ref(0);
  let paraDesfazer = null;
  let ultimoPedido = null;
  let fila = Promise.resolve();

  const mandar = campos => {
    const vez = fila.then(() =>
      store.dispatch('inboxes/updateInbox', {
        id: idDoCanal(),
        formData: false,
        ...campos,
      })
    );
    fila = vez.catch(() => {});
    return vez;
  };

  // `antes`: os mesmos campos com o valor de antes, para o "Desfazer". Sem ele, o cartão não oferece desfazer.
  const salvar = async (campos, antes = null) => {
    const pedido = { campos, antes };
    ultimoPedido = pedido;
    estado.value = 'salvando';
    try {
      await mandar(campos);
      if (ultimoPedido === pedido) {
        paraDesfazer = antes;
        estado.value = 'salvo';
        falhas.value = 0;
      }
      return true;
    } catch {
      if (ultimoPedido === pedido) {
        estado.value = 'erro';
        falhas.value += 1;
      }
      return false;
    }
  };

  const desfazer = async () => {
    if (!paraDesfazer) return false;
    const campos = paraDesfazer;
    const pedido = { campos, antes: null };
    ultimoPedido = pedido;
    estado.value = 'salvando';
    try {
      await mandar(campos);
      if (ultimoPedido === pedido) {
        paraDesfazer = null;
        estado.value = 'desfeito';
        falhas.value = 0;
      }
      return true;
    } catch {
      if (ultimoPedido === pedido) {
        estado.value = 'erro';
        falhas.value += 1;
      }
      return false;
    }
  };

  const tentarDeNovo = () =>
    ultimoPedido
      ? salvar(ultimoPedido.campos, ultimoPedido.antes)
      : Promise.resolve(false);

  const podeDesfazer = () => Boolean(paraDesfazer);

  return { estado, falhas, salvar, desfazer, tentarDeNovo, podeDesfazer };
};
