import { computed, ref } from 'vue';
import { createSharedComposable } from '@vueuse/core';
import { useI18n } from 'vue-i18n';
import AutonomiaInsuranceAPI from 'dashboard/api/autonomiaInsurance';
import { problemasDoAgente, situacaoDaConexao } from './situacaoDoAgente';
import { paradoPeloPlano } from '../plano/usePlanoDaCotacao';
import { statusDaConexao } from '../conexao/statusDaConexao';

// #3704 — o Agente de Cotação da conta, lido uma vez e dividido entre o topo da página (TopoDoAgente) e o corpo da aba
// (CorpoDoAgente), que ficam em lugares diferentes: o topo vem antes das abas.
//
// `estado` diz o que a tela mostra:
//   carregando — ainda lendo;
//   falhou     — a leitura não voltou: a tela não sabe se o agente existe e não oferece criar por engano;
//   cotando    — existe, está ligado, tem onde atender, sabe cotar ao menos um produto e a conexão com o Aggilizador
//                está pronta (o selo verde só quando ele cota de verdade);
//   sem_canal | pausado | conexao | sem_produto — o primeiro problema do agente, na ordem da decisão 5
//                (situacaoDoAgente.js); os outros estão em `problemas`;
//   outro      — sem agente (PR 2 da #3704).
function useAgente() {
  const { t } = useI18n();
  const agente = ref(null);
  const carregando = ref(true);
  const falhou = ref(false);
  // Quantas vezes seguidas a leitura falhou: na segunda, a tela oferece o suporte.
  const falhas = ref(0);
  // A medida da conta: um número, ou null quando ainda não leu ou não deu para ler (`cotacoesFalhou`).
  const cotacoes = ref(null);
  const cotacoesFalhou = ref(false);
  // O status da conexão com o Aggilizador (null quando não deu para ler) e o que veio com ele (a causa da falha).
  const conexao = ref(null);
  const dadosDaConexao = ref(null);

  const lerCotacoes = async () => {
    cotacoesFalhou.value = false;
    try {
      const { data } = await AutonomiaInsuranceAPI.getMeasurement();
      const n = data.payload?.quotes;
      if (!Number.isInteger(n)) throw new Error('medida sem quotes');
      cotacoes.value = n;
    } catch (e) {
      cotacoes.value = null;
      cotacoesFalhou.value = true;
    }
  };

  const lerConexao = async () => {
    try {
      const { data } = await AutonomiaInsuranceAPI.getConnection();
      dadosDaConexao.value = data.payload || null;
      conexao.value = data.payload?.status || null;
    } catch (e) {
      dadosDaConexao.value = null;
      conexao.value = null;
    }
    statusDaConexao.value = conexao.value;
  };

  // A medida não segura a tela: o quadro das cotações mostra o número quando ele chegar.
  const carregar = async () => {
    carregando.value = true;
    falhou.value = false;
    cotacoes.value = null;
    cotacoesFalhou.value = false;
    try {
      const [{ data }] = await Promise.all([
        AutonomiaInsuranceAPI.getQuoteAgent(),
        lerConexao(),
      ]);
      agente.value = data.payload;
      falhas.value = 0;
      if (agente.value) lerCotacoes();
    } catch (e) {
      agente.value = null;
      falhou.value = true;
      falhas.value += 1;
    } finally {
      carregando.value = false;
    }
  };

  // Relê o agente e a conexão sem o esqueleto (voltando à aba Agente): o "Conferir agora" da Conexão pode mudar o
  // status e os ramos habilitados, e o que o agente cota depende deles. Sem agente também: a conexão que acabou de ficar
  // pronta muda os passos. Se a releitura falhar, fica o que já estava.
  const atualizar = async () => {
    if (carregando.value || falhou.value) return;
    try {
      const [{ data }] = await Promise.all([
        AutonomiaInsuranceAPI.getQuoteAgent(),
        lerConexao(),
      ]);
      agente.value = data.payload;
    } catch (e) {
      // fica o que já estava na tela
    }
  };

  const produtos = computed(() => agente.value?.specialists || []);
  // A1 (#3709): os canais em que o agente atende, quando o servidor já os manda.
  const canais = computed(() => agente.value?.channels || []);
  // O nome que a conta deu ao agente; sem agente, "o Agente de Cotação". Nenhum texto fixa um nome.
  const nome = computed(
    () => agente.value?.name?.trim() || t('INSURANCE.AGENTE_NOVO.SEM_NOME')
  );
  // O primeiro canal em que ele atende ('' antes do A1 ou sem canal).
  const canal = computed(() => canais.value[0]?.name || '');
  const pausado = computed(
    () =>
      Boolean(agente.value) &&
      (!agente.value.enabled || agente.value.status === 'paused')
  );

  // Tentando de novo depois de uma falha: a tela segue mostrando o problema, com o botão girando, em vez de sumir com
  // ele (quem usa teclado ou leitor de tela não perde o lugar).
  const tentando = computed(() => carregando.value && falhas.value > 0);

  // A conexão vista do Agente (pronta, senha, fora…) e os problemas do agente, em ordem.
  const situacaoConexao = computed(() =>
    situacaoDaConexao(dadosDaConexao.value)
  );
  const problemas = computed(() =>
    agente.value
      ? problemasDoAgente({
          agente: agente.value,
          produtos: produtos.value,
          conexao: situacaoConexao.value,
          paradoPeloPlano: paradoPeloPlano.value,
        })
      : []
  );

  const estado = computed(() => {
    if (tentando.value) return 'falhou';
    if (carregando.value) return 'carregando';
    if (falhou.value) return 'falhou';
    if (!agente.value) return 'sem_agente'; // #3704 PR 2: a tela de criar (SemAgente)
    return problemas.value[0] || 'cotando';
  });

  // Alterou "Como o agente atende": o servidor devolve o agente inteiro.
  const trocar = payload => {
    if (payload) agente.value = payload;
  };

  return {
    agente,
    estado,
    falhas,
    tentando,
    nome,
    produtos,
    especialistas: produtos,
    canais,
    canal,
    pausado,
    conexao,
    dadosDaConexao,
    situacaoConexao,
    problemas,
    cotacoes,
    cotacoesFalhou,
    lerCotacoes,
    carregar,
    atualizar,
    trocar,
  };
}

export const useAgenteDaCotacao = createSharedComposable(useAgente);
