import { computed, ref } from 'vue';
import { createSharedComposable } from '@vueuse/core';
import AutonomiaInsuranceAPI from 'dashboard/api/autonomiaInsurance';

// #3704 — o Agente de Cotação da conta, lido uma vez e dividido entre o topo da página (TopoDoAgente) e o corpo da aba
// (CorpoDoAgente), que ficam em lugares diferentes: o topo vem antes das abas.
//
// `estado` diz o que a tela mostra:
//   carregando — ainda lendo;
//   falhou     — a leitura não voltou: a tela não sabe se o agente existe e não oferece criar por engano;
//   cotando    — existe, está ligado, tem onde atender e sabe cotar ao menos um produto;
//   outro      — os demais (sem agente, sem canal, pausado, sem produto). Ganham tela própria nos PRs seguintes da
//                #3704; até lá, a aba antiga mostra esses casos dentro da moldura nova.
function useAgente() {
  const agente = ref(null);
  const carregando = ref(true);
  const falhou = ref(false);
  // Quantas vezes seguidas a leitura falhou: na segunda, a tela oferece o suporte.
  const falhas = ref(0);
  // A medida da conta: um número, ou null quando ainda não leu ou não deu para ler (`cotacoesFalhou`).
  const cotacoes = ref(null);
  const cotacoesFalhou = ref(false);

  const lerCotacoes = async () => {
    cotacoesFalhou.value = false;
    try {
      const { data } = await AutonomiaInsuranceAPI.getMeasurement();
      cotacoes.value = Number(data.payload?.quotes) || 0;
    } catch (e) {
      cotacoes.value = null;
      cotacoesFalhou.value = true;
    }
  };

  const carregar = async () => {
    carregando.value = true;
    falhou.value = false;
    try {
      const { data } = await AutonomiaInsuranceAPI.getQuoteAgent();
      agente.value = data.payload;
      falhas.value = 0;
      if (agente.value) await lerCotacoes();
    } catch (e) {
      agente.value = null;
      falhou.value = true;
      falhas.value += 1;
    } finally {
      carregando.value = false;
    }
  };

  const produtos = computed(() => agente.value?.specialists || []);
  // A1 (#3704): os canais em que o agente atende, quando o servidor já os manda.
  const canais = computed(() => agente.value?.channels || []);

  const estado = computed(() => {
    if (carregando.value) return 'carregando';
    if (falhou.value) return 'falhou';
    const a = agente.value;
    const cota =
      a &&
      a.enabled &&
      a.status === 'active' &&
      a.tem_onde_trabalhar &&
      produtos.value.length > 0;
    return cota ? 'cotando' : 'outro';
  });

  // Alterou "Como o agente atende": o servidor devolve o agente inteiro.
  const trocar = payload => {
    if (payload) agente.value = payload;
  };

  return {
    agente,
    estado,
    falhas,
    produtos,
    canais,
    cotacoes,
    cotacoesFalhou,
    carregar,
    trocar,
  };
}

export const useAgenteDaCotacao = createSharedComposable(useAgente);
