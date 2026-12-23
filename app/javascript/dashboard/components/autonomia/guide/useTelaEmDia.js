// O Guia mudou a conta: só o que mudou se atualiza (#4084).
//
// As listas que o painel inteiro usa são relidas no lugar. A tela que mostra o
// que mudou se relê sozinha, quando sabe (useContaMudou), ou é refeita. Com a
// pessoa no meio de algo ela nunca é refeita: fica para quando ela voltar ali.
import { nextTick, onBeforeUnmount, onMounted, readonly, ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useStore } from 'vuex';
import { aoMudarConta, recursoDaAcao, relerNasTelas } from './contaMudou';
import {
  relerListasDaTela,
  relerListasDoPainel,
  telaMostra,
} from './recursosDaConta';
import { refazerTelaGuardada } from './telaGuardada';
import { acompanharTelaEmUso, telaEmUso } from './telaEmUso';

export function useTelaEmDia() {
  const { dispatch } = useStore();
  const route = useRoute();
  const router = useRouter();
  const versaoDaTela = ref(0);
  // Quando cada recurso mudou e desde quando cada tela está em dia, contado em
  // mudanças do Guia. Tela nova já nasce em dia.
  let agora = 0;
  const mudouEm = new Map();
  const emDiaDesde = new WeakMap();

  // O que a tela aberta mostra e ainda está como era antes.
  const atrasados = () => {
    // A mais funda que está montada: há rota filha que só serve de endereço.
    const tela = route.matched
      .map(({ instances }) => instances.default)
      .filter(Boolean)
      .at(-1);
    if (!tela) return [];
    if (!emDiaDesde.has(tela)) emDiaDesde.set(tela, agora);
    return [...mudouEm.keys()].filter(
      recurso =>
        mudouEm.get(recurso) > emDiaDesde.get(tela) &&
        telaMostra(route, recurso)
    );
  };

  const refazerTela = () => {
    if (!refazerTelaGuardada(route.path)) versaoDaTela.value += 1;
  };

  const atualizar = async acoes => {
    const recursos = [
      ...new Set((acoes.length ? acoes : ['']).map(recursoDaAcao)),
    ];
    await relerListasDoPainel(recursos, dispatch);
    const semDona = relerNasTelas(recursos);
    // Marca a tela aberta antes da mudança: ela é de antes.
    atrasados();
    agora += 1;
    semDona.forEach(recurso => mudouEm.set(recurso, agora));
    if (!atrasados().length) return;
    if (telaEmUso()) relerListasDaTela(semDona, dispatch, route);
    else refazerTela();
  };

  // Voltando a uma tela que ficou para depois, ela é refeita. A que acabou de
  // nascer já está em dia, e a que guarda algo pela metade espera.
  const aoNavegar = (para, de, falha) => {
    if (falha || para.path === de.path) return;
    nextTick(() => {
      if (atrasados().length && !telaEmUso()) refazerTela();
    });
  };

  const parar = [];
  onMounted(() => {
    parar.push(
      acompanharTelaEmUso(),
      aoMudarConta(atualizar),
      // Marca a tela que sai: se ela ficar guardada, sabe-se até onde está em dia.
      router.beforeResolve(() => {
        atrasados();
      }),
      router.afterEach(aoNavegar)
    );
  });
  onBeforeUnmount(() => parar.forEach(desligar => desligar()));

  return { versaoDaTela: readonly(versaoDaTela) };
}
