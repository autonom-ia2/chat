import { computed, onBeforeUnmount, ref } from 'vue';
import { useRoute } from 'vue-router';

// #4087 — a tela já é uma conversa com o Guia: a entrada dele e o painel lateral
// somem, porque abririam a mesma conversa uma segunda vez. Rota inteira assim diz
// em `meta.guiaEmbutido`; nos Primeiros passos, a mesma rota mostra telas com e sem
// o Guia, e quem avisa é a tela, enquanto estiver montada.
// Conta as montadas: ao trocar de uma para outra, a nova entra antes de a antiga sair.
const montadas = ref(0);

export const useTelaComGuia = () => {
  montadas.value += 1;
  onBeforeUnmount(() => {
    montadas.value -= 1;
  });
};

// A própria tela está conversando com ela: também não cabe a conversa por voz do painel (#4086).
export const telaConversa = computed(() => montadas.value > 0);

export const useTelaTemGuia = () => {
  const route = useRoute();
  return computed(
    () => route?.meta?.guiaEmbutido === true || telaConversa.value
  );
};
