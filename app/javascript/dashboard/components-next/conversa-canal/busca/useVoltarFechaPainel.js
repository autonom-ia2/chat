// #3408 — no celular o painel da busca cobre a conversa, e o voltar do Android (ou o gesto de voltar) tem de fechar o
// painel, não sair da conversa. O painel ganha um passo próprio no histórico, no mesmo endereço. O roteador fica sem
// ouvir o voltar enquanto esse passo existe: ele leria o passo como "mesma tela" e voltaria mais um, para fora da conversa.
import { onBeforeUnmount, onMounted, watch } from 'vue';
import { useRouter } from 'vue-router';

// #3467 — a galeria usa o mesmo passo, com outra marca. Com dois passos abertos (galeria sobre a busca), o voltar
// fecha só o de cima, e o roteador só volta a ouvir quando não sobra nenhum.
let passosAbertos = 0;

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
    passosAbertos = Math.max(passosAbertos - 1, 0);
    if (!passosAbertos) router.listening = true;
  };

  const aoVoltar = () => {
    // Ainda dentro do nosso passo: o voltar tirou o passo de outro painel, aberto por cima.
    if (!comPasso || window.history.state?.[marca]) return;
    devolverAoRoteador();
    // Saída pedida por nós (X, seta, Esc): quem pediu já está fechando; só o voltar do aparelho fecha daqui.
    if (aoSair) aoSair();
    else fechar();
  };

  const entrar = () => {
    if (comPasso) return;
    window.history.pushState({ ...window.history.state, [marca]: true }, '');
    comPasso = true;
    passosAbertos += 1;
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
