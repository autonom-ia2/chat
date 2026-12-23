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
import { acompanharTelaEmUso, telaEmUso } from './telaEmUso';

// A raiz da tela que esta navegação tira da frente. Na mesma tela (só mudou a
// aba ou o id), nada sai.
const raizDaTelaQueSai = (para, de) => {
  const tela = de.matched.at(-1);
  if (tela === para.matched.at(-1)) return null;
  return tela?.instances.default?.$el;
};

export function useTelaEmDia() {
  const { dispatch } = useStore();
  const route = useRoute();
  const router = useRouter();
  const versaoDaTela = ref(0);
  let pendentes = [];

  const mostraPendente = rota =>
    pendentes.some(recurso => telaMostra(rota, recurso));

  const refazerTela = () => {
    pendentes = [];
    versaoDaTela.value += 1;
  };

  const atualizar = async acoes => {
    const recursos = [
      ...new Set((acoes.length ? acoes : ['']).map(recursoDaAcao)),
    ];
    await relerListasDoPainel(recursos, dispatch);
    const semDona = relerNasTelas(recursos);
    pendentes = [...new Set([...pendentes, ...semDona])];
    if (!mostraPendente(route)) return;
    if (telaEmUso()) {
      relerListasDaTela(
        semDona.filter(recurso => telaMostra(route, recurso)),
        dispatch
      );
      return;
    }
    refazerTela();
  };

  // Chegando numa tela que ficou para depois, ela já nasce em dia. Se o que a
  // pessoa digitava veio junto (a troca de aba de um mesmo formulário), espera.
  const aoNavegar = (para, de, falha) => {
    if (falha || para.path === de.path || !mostraPendente(para)) return;
    if (!telaEmUso(raizDaTelaQueSai(para, de))) {
      refazerTela();
      return;
    }
    nextTick(() => {
      if (mostraPendente(route) && !telaEmUso()) refazerTela();
    });
  };

  const parar = [];
  onMounted(() => {
    parar.push(
      acompanharTelaEmUso(),
      aoMudarConta(atualizar),
      router.afterEach(aoNavegar)
    );
  });
  onBeforeUnmount(() => parar.forEach(desligar => desligar()));

  return { versaoDaTela: readonly(versaoDaTela) };
}
