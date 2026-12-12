import { computed, ref } from 'vue';
import { createSharedComposable } from '@vueuse/core';
import { useI18n } from 'vue-i18n';
import AutonomiaInsuranceAPI from 'dashboard/api/autonomiaInsurance';
import { CONNECTION_STATES } from '../../insuranceContract';

// #3704 — o Agente de Cotação da conta, lido uma vez e dividido entre o topo da página (TopoDoAgente) e o corpo da aba
// (CorpoDoAgente), que ficam em lugares diferentes: o topo vem antes das abas.
//
// `estado` diz o que a tela mostra:
//   carregando — ainda lendo;
//   falhou     — a leitura não voltou: a tela não sabe se o agente existe e não oferece criar por engano;
//   sem-agente — a leitura voltou e a conta ainda não tem o agente: a aba convida a criar (PR 2);
//   cotando    — existe, está ligado, tem onde atender, sabe cotar ao menos um produto e a conexão com o Aggilizador
//                está pronta (o selo verde só quando ele cota de verdade);
//   outro      — os demais (sem canal, pausado, sem produto, conexão com problema ou não lida). Ganham
//                tela própria nos PRs seguintes da #3704; até lá, a aba antiga mostra esses casos dentro da moldura nova.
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
  // O status da conexão com o Aggilizador (null quando não deu para ler).
  const conexao = ref(null);
  // A leitura da conexão falhou (diferente de "não configurada", que também chega como null).
  const conexaoFalhou = ref(false);
  // A gaveta "Criar o Agente de Cotação" aberta: o botão fica no topo, a gaveta no corpo.
  const criando = ref(false);
  // O 409 da criação: alguém já tinha criado. O que a pessoa escreveu não foi usado, e o corpo diz isso.
  const jaExistia = ref(false);
  // Muda a cada resultado novo (carregar, criar, alterar): uma releitura que saiu antes dele é descartada, para um GET
  // atrasado não apagar da tela o agente que acabou de ser criado.
  let versao = 0;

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
      conexao.value = data.payload?.status || null;
      conexaoFalhou.value = false;
    } catch (e) {
      conexao.value = null;
      conexaoFalhou.value = true;
    }
  };

  // A medida não segura a tela: o quadro das cotações mostra o número quando ele chegar.
  const carregar = async () => {
    versao += 1;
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
  // status e os ramos habilitados, e o que o agente cota depende deles. Se a releitura falhar, fica o que já estava.
  // Sem agente, também relê: alguém pode ter criado em outra aba do navegador.
  const atualizar = async () => {
    if (carregando.value || falhou.value) return;
    const minha = versao;
    try {
      const [{ data }] = await Promise.all([
        AutonomiaInsuranceAPI.getQuoteAgent(),
        lerConexao(),
      ]);
      if (minha !== versao) return;
      const antes = agente.value;
      agente.value = data.payload;
      if (!antes && agente.value) lerCotacoes();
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

  const estado = computed(() => {
    if (tentando.value) return 'falhou';
    if (carregando.value) return 'carregando';
    if (falhou.value) return 'falhou';
    const a = agente.value;
    if (!a) return 'sem-agente';
    const cota =
      a &&
      a.enabled &&
      a.status === 'active' &&
      a.tem_onde_trabalhar &&
      produtos.value.length > 0 &&
      conexao.value === CONNECTION_STATES.READY;
    return cota ? 'cotando' : 'outro';
  });

  // Alterou "Como o agente atende": o servidor devolve o agente inteiro. O aviso do 409 ("o que você escreveu não foi
  // usado") já não vale depois de alterar (#3574).
  const trocar = payload => {
    versao += 1;
    if (payload) agente.value = payload;
    jaExistia.value = false;
  };

  // Criou (201) ou já existia (409, que traz o agente que existe): a tela passa a mostrar esse agente.
  const chegou = (payload, { existia = false } = {}) => {
    if (!payload) return;
    versao += 1;
    agente.value = payload;
    jaExistia.value = existia;
    criando.value = false;
    lerCotacoes();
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
    conexaoFalhou,
    cotacoes,
    cotacoesFalhou,
    criando,
    jaExistia,
    carregar,
    atualizar,
    trocar,
    chegou,
  };
}

export const useAgenteDaCotacao = createSharedComposable(useAgente);
