import { computed, nextTick, reactive, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useDocumentVisibility, useIntersectionObserver } from '@vueuse/core';
import { usePainelDoGuia } from 'dashboard/composables/usePainelDoGuia';
import AutonomiaGuideAPI from 'dashboard/api/autonomiaGuide';
import { useAutonomiaGuideStore } from 'dashboard/store/modules/autonomiaGuide';
import { useAvisosDoGuia } from './useAvisosDoGuia';

// O que aparece na conversa quando o painel abre: a conversa guardada ou, com
// aviso novo, a conversa com o aviso (#4084).
export function useAvisosNaConversa({
  embutido,
  showPanel,
  // A conversa está na tela: sem o histórico nem "O que eu sei" no lugar dela.
  conversaAVista,
  // A área da conversa que rola.
  lista,
  isSending,
  abrindoConversa,
  falhouAoAbrir,
  abrirConversa,
  reabrirConversaAtual,
}) {
  const route = useRoute();
  const router = useRouter();
  const { abrir } = usePainelDoGuia();
  const store = useAutonomiaGuideStore();
  const { messages } = store;
  const paginaVisivel = useDocumentVisibility();

  // #935 — o aviso é um turno da conversa mais recente. Os que ainda não foram
  // vistos e já estão na conversa carregada:
  const { naoVistos, marcarVistos } = useAvisosDoGuia();
  const novosNaConversa = computed(() =>
    messages
      .map(item => item.aviso?.id)
      .filter(id => naoVistos.value.includes(id))
  );

  // Visto é o que apareceu na frente da pessoa: dentro da parte da conversa que
  // está à vista, na aba que ela está olhando.
  const FOLGA_PX = 24;
  const cartoes = ref([]);
  const aVista = reactive(new Set());
  const cartaoDoAviso = id =>
    lista.value?.querySelector(`[data-aviso-id="${id}"]`);
  useIntersectionObserver(
    cartoes,
    entradas =>
      entradas.forEach(({ target, isIntersecting }) => {
        const id = Number(target.dataset.avisoId);
        if (isIntersecting) aVista.add(id);
        else aVista.delete(id);
      }),
    { root: lista, rootMargin: `-${FOLGA_PX}px 0px`, threshold: 0 }
  );
  watch(
    [novosNaConversa, conversaAVista, lista],
    () => {
      cartoes.value = conversaAVista.value
        ? novosNaConversa.value.map(cartaoDoAviso).filter(Boolean)
        : [];
      if (!cartoes.value.length) aVista.clear();
    },
    { immediate: true, flush: 'post' }
  );
  watch(
    () =>
      conversaAVista.value && paginaVisivel.value === 'visible'
        ? novosNaConversa.value.filter(id => aVista.has(id))
        : [],
    ids => {
      if (!embutido) marcarVistos(ids);
    },
    { immediate: true }
  );

  // A conversa de um aviso novo: quase sempre a mais recente. Se a pessoa já
  // perguntou em outra depois dele, a do aviso.
  const conversaDoAviso = async () => {
    const atual = await AutonomiaGuideAPI.conversaAtual();
    const temAviso = (atual.data?.turnos || []).some(turno =>
      naoVistos.value.includes(turno.aviso_id)
    );
    if (temAviso) return atual;
    const { data } = await AutonomiaGuideAPI.avisos('novo');
    const id = data?.avisos?.find(aviso => aviso.conversa_id)?.conversa_id;
    return id && id !== atual.data?.id ? AutonomiaGuideAPI.conversa(id) : atual;
  };

  // A conversa abre no primeiro aviso novo; os de baixo a pessoa lê rolando.
  const mostrarPrimeiroAviso = async () => {
    await nextTick();
    await nextTick();
    cartaoDoAviso(novosNaConversa.value[0])?.scrollIntoView?.({
      block: 'start',
    });
  };

  const trazerAviso = async () => {
    if (isSending.value) return;
    await abrirConversa(conversaDoAviso, () => {
      falhouAoAbrir.value = true;
    });
    mostrarPrimeiroAviso();
  };

  // Chegou com a pessoa lendo: entra no fim da conversa que está na tela. Se ele
  // é de outra, nada muda aqui, e o número segue na entrada do Guia.
  // Quem está abrindo outra conversa fica com a que escolheu.
  const ocupada = () => isSending.value || abrindoConversa.value;
  const trazerParaAConversaAberta = async () => {
    if (ocupada() || store.arquivos.length) return;
    const lendo = store.conversaAtual();
    try {
      const resposta = await AutonomiaGuideAPI.conversaAtual();
      const mesma = resposta.data?.id === lendo;
      const continuaLendo = store.conversaAtual() === lendo && !ocupada();
      if (mesma && continuaLendo)
        abrirConversa(
          async () => resposta,
          () => {}
        );
    } catch {
      // o número continua na entrada do Guia
    }
  };

  // #861 — abrir o painel reabre a conversa guardada. Aqui embaixo, e não junto
  // do `watch` da Central: precisa de tudo o que a conversa usa já definido.
  watch(
    showPanel,
    aberto => {
      if (!aberto) return;
      if (naoVistos.value.length > 0 && !embutido) trazerAviso();
      else reabrirConversaAtual();
    },
    { immediate: true }
  );

  watch(naoVistos, (novos, antes) => {
    if (embutido || !showPanel.value || novos.length <= antes.length) return;
    if (novosNaConversa.value.length === novos.length) return;
    if (messages.length) trazerParaAConversaAberta();
    else trazerAviso();
  });

  // #944 — o link do push e do e-mail do aviso urgente (`?guia=aviso`) abre o
  // painel, que reabre a conversa do aviso. O parâmetro sai do endereço: recarregar
  // a página não abre o Guia de novo.
  watch(
    () => route?.query?.guia,
    guia => {
      if (embutido || !guia) return;
      abrir();
      const query = Object.fromEntries(
        Object.entries(route.query).filter(([chave]) => chave !== 'guia')
      );
      router.replace({ query });
    },
    { immediate: true }
  );
}
