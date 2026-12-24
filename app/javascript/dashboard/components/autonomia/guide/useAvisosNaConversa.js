import { computed, nextTick, reactive, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import {
  until,
  useDocumentVisibility,
  useIntersectionObserver,
} from '@vueuse/core';
import { useMapGetter } from 'dashboard/composables/store';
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
  temMensagemPorSair,
  falhouAoAbrir,
  abrirConversa,
  reabrirConversaAtual,
  // Tira o histórico e "O que eu sei" da frente da conversa.
  voltarParaAConversa,
  // Na conversa por voz, o painel abre para o que ela está fazendo (#4086): o aviso espera, com o número no Guia.
  ficarNaConversa = () => false,
}) {
  const route = useRoute();
  const router = useRouter();
  const accountId = useMapGetter('getCurrentAccountId');
  const store = useAutonomiaGuideStore();
  const { messages } = store;
  const paginaVisivel = useDocumentVisibility();

  // #935 — o aviso é um turno da conversa mais recente. Os que ainda não foram
  // vistos e já estão na conversa carregada:
  const { naoVistos, marcarVistos, pedidos, abrirNoAviso } = useAvisosDoGuia();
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

  // Quem está abrindo outra conversa fica com a que escolheu.
  const ocupada = () => isSending.value || abrindoConversa.value;

  // A conversa abre no primeiro aviso novo; os de baixo a pessoa lê rolando.
  const mostrarPrimeiroAviso = async () => {
    await nextTick();
    await nextTick();
    cartaoDoAviso(novosNaConversa.value[0])?.scrollIntoView?.({
      block: 'start',
    });
  };

  // O aviso que chega sozinho não tira a pessoa do ponto que ela lê. Quem já estava
  // no fim acompanha a conversa e vê o aviso chegar.
  const semPerderOPonto = async acrescentar => {
    const el = lista.value;
    const topo = el?.scrollTop;
    const noFim = !el || el.scrollHeight - topo - el.clientHeight <= FOLGA_PX;
    acrescentar();
    if (noFim) return;
    await nextTick();
    await nextTick();
    el.scrollTop = topo;
  };

  const acrescentarNovos = ({ data }) =>
    store.acrescentarAvisos(
      (data?.turnos || []).filter(turno =>
        naoVistos.value.includes(turno.aviso_id)
      )
    );

  // Busca sem mexer no que está na tela. A conversa que veio é a que a pessoa lê?
  // O aviso entra no fim dela, e o que ela escreveu e ainda não chegou ao servidor
  // continua lá. `outra`: a que veio é diferente, e a pessoa ficou parada na dela.
  const juntarNaConversaAberta = async buscar => {
    const lendo = store.conversaAtual();
    const mensagens = messages.length;
    if (ocupada()) return null;
    try {
      const resposta = await buscar();
      if (ocupada() || store.conversaAtual() !== lendo) return null;
      if (lendo && resposta.data?.id === lendo) {
        await semPerderOPonto(() => acrescentarNovos(resposta));
        return null;
      }
      return messages.length === mensagens ? { outra: resposta } : null;
    } catch {
      // o número continua na entrada do Guia
      return null;
    }
  };

  const trazerAviso = async () => {
    if (ocupada()) return;
    let buscar = conversaDoAviso;
    if (messages.length) {
      const veio = await juntarNaConversaAberta(conversaDoAviso);
      if (!veio) {
        mostrarPrimeiroAviso();
        return;
      }
      // A mensagem que ainda espera a foto subir, ou que não foi enviada, só existe
      // na tela (#4083): o aviso entra embaixo dela, sem trocar a conversa.
      if (temMensagemPorSair()) {
        acrescentarNovos(veio.outra);
        mostrarPrimeiroAviso();
        return;
      }
      buscar = async () => veio.outra;
    }
    await abrirConversa(buscar, () => {
      falhouAoAbrir.value = true;
    });
    mostrarPrimeiroAviso();
  };

  // #861 — abrir o painel reabre a conversa guardada. Aqui embaixo, e não junto
  // do `watch` da Central: precisa de tudo o que a conversa usa já definido.
  watch(
    showPanel,
    aberto => {
      if (!aberto) return;
      if (naoVistos.value.length > 0 && !embutido && !ficarNaConversa())
        trazerAviso();
      else reabrirConversaAtual();
    },
    { immediate: true }
  );

  watch(naoVistos, (novos, antes) => {
    if (embutido || !showPanel.value || novos.length <= antes.length) return;
    if (novosNaConversa.value.length === novos.length || ficarNaConversa())
      return;
    // Com a pessoa lendo outra conversa nada muda, e o número segue no Guia.
    if (messages.length)
      juntarNaConversaAberta(() => AutonomiaGuideAPI.conversaAtual());
    else trazerAviso();
  });

  // Tocou no aviso com o Guia aberto. No meio de uma resposta, espera ela chegar.
  watch(pedidos, async pedido => {
    if (embutido || !showPanel.value) return;
    const conta = accountId.value;
    // Depois do toque, a pessoa abriu outra conversa ou começou uma nova. A que já
    // estava abrindo esvazia e enche a tela no mesmo passo, e não conta.
    let escolheuOutra = false;
    const parar = watch(
      [abrindoConversa, () => messages.length],
      ([abrindo, tem], [abria, tinha]) => {
        if ((abrindo && !abria) || (tinha && !tem)) escolheuOutra = true;
      }
    );
    voltarParaAConversa();
    await until(ocupada).toBe(false);
    await nextTick();
    parar();
    // Vale a última escolha: outra conversa, conversa nova ou o painel fechado.
    const mudou =
      escolheuOutra ||
      !showPanel.value ||
      pedidos.value !== pedido ||
      accountId.value !== conta;
    if (!mudou) trazerAviso();
  });

  // #944 — o link do push e do e-mail do aviso urgente (`?guia=aviso`) abre o
  // painel, que reabre a conversa do aviso. O parâmetro sai do endereço: recarregar
  // a página não abre o Guia de novo.
  watch(
    () => route?.query?.guia,
    guia => {
      if (embutido || !guia) return;
      abrirNoAviso();
      const query = Object.fromEntries(
        Object.entries(route.query).filter(([chave]) => chave !== 'guia')
      );
      router.replace({ query });
    },
    { immediate: true }
  );
}
