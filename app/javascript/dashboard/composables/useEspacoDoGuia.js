import { computed, onBeforeUnmount, reactive, readonly, watch } from 'vue';

// O Guia nunca fica por cima do trabalho (#4084): ele tem lugar próprio, ao lado
// no computador e embaixo no celular, e a tela, as janelas e as gavetas terminam
// onde ele começa. Este é o tamanho dele, em px, para quem precisa terminar
// antes: o que mora na página já termina sozinho (a moldura do Dashboard.vue); o
// que é desenhado fora dela (janela nativa, gaveta no `body`) usa as variáveis
// `--guia-ao-lado` e `--guia-embaixo`.
const espaco = reactive({ aoLado: 0, embaixo: 0 });
const VARIAVEL = { aoLado: '--guia-ao-lado', embaixo: '--guia-embaixo' };

// Cada componente reserva o seu, e o lado é a soma: quem sai não apaga o lugar de
// quem ficou.
const reservas = { aoLado: new Map(), embaixo: new Map() };
const reservar = (lado, dono, tamanho) => {
  if (tamanho) reservas[lado].set(dono, tamanho);
  else reservas[lado].delete(dono);
  const total = [...reservas[lado].values()].reduce((a, b) => a + b, 0);
  espaco[lado] = total;
  const raiz = document.documentElement.style;
  if (total) raiz.setProperty(VARIAVEL[lado], `${total}px`);
  else raiz.removeProperty(VARIAVEL[lado]);
};

// `tamanho`: ref com os px que o componente ocupa agora (0 = nada).
export const useReservarEspaco = (lado, tamanho) => {
  const dono = Symbol(lado);
  watch(tamanho, valor => reservar(lado, dono, valor), { immediate: true });
  onBeforeUnmount(() => reservar(lado, dono, 0));
};

export const guiaOcupaEspaco = computed(
  () => espaco.aoLado > 0 || espaco.embaixo > 0
);
export const espacoDoGuia = readonly(espaco);
