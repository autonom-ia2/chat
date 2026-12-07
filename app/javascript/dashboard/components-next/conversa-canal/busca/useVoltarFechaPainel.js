// #3408 — no celular o painel da busca cobre a conversa, e o voltar do Android (ou o gesto de voltar) tem de fechar o
// painel, não sair da conversa. O painel ganha um passo próprio no histórico, no mesmo endereço. O roteador fica sem
// ouvir o voltar enquanto esse passo existe: ele leria o passo como "mesma tela" e voltaria mais um, para fora da conversa.
import { onBeforeUnmount, onMounted, watch } from 'vue';
import { useRouter } from 'vue-router';

export const useVoltarFechaPainel = (
  cobre,
  fechar,
  marca = 'buscaNaConversa'
) => {
  const router = useRouter();
  let comPasso = false;
  let saida = null;
  let aoSair = null;

  const devolverAoRoteador = () => {
    comPasso = false;
    router.listening = true;
  };

  const aoVoltar = () => {
    if (!comPasso) return;
    devolverAoRoteador();
    fechar();
    aoSair?.();
  };

  const entrar = () => {
    if (comPasso) return;
    window.history.pushState({ ...window.history.state, [marca]: true }, '');
    comPasso = true;
    router.listening = false;
  };

  // Fechou pelo X, pela seta ou indo a uma mensagem: tira o passo do histórico. Resolve quando o voltar terminou, para
  // quem vai navegar logo depois (buscar em todas as conversas).
  const sair = () => {
    if (!comPasso) return Promise.resolve();
    if (!window.history.state?.[marca]) {
      devolverAoRoteador();
      return Promise.resolve();
    }
    saida ||= new Promise(resolve => {
      aoSair = () => {
        saida = null;
        aoSair = null;
        resolve();
      };
      window.history.back();
    });
    return saida;
  };

  watch(cobre, sim => (sim ? entrar() : sair()), { immediate: true });
  onMounted(() => window.addEventListener('popstate', aoVoltar));
  onBeforeUnmount(() => {
    window.removeEventListener('popstate', aoVoltar);
    if (comPasso) devolverAoRoteador();
  });

  return { sair };
};
