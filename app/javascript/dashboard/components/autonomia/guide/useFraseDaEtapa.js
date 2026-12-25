import { computed, onBeforeUnmount, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';

// O recurso que o Guia está lendo -> o nome que a pessoa conhece. Vale o começo
// do caminho; o mais específico vem primeiro. O que não está aqui diz "Procurando
// as informações…": a tela nunca mostra o nome técnico.
const LEITURAS = [
  ['crm/reports', 'READ_REPORTS'],
  ['crm/numeros', 'READ_REPORTS'],
  ['crm/conversations', 'READ_CONVERSATIONS'],
  ['crm/contacts', 'READ_CONTACTS'],
  ['crm/calendar', 'READ_CALENDAR'],
  ['crm/meetings', 'READ_CALENDAR'],
  ['crm/cards', 'READ_FUNNEL'],
  ['crm/kanban', 'READ_FUNNEL'],
  ['crm/pipelines', 'READ_FUNNEL'],
  ['crm/stages', 'READ_FUNNEL'],
  ['autonomia/agents', 'READ_AI_AGENTS'],
  ['autonomia/automacoes', 'READ_AUTOMATIONS'],
  ['automation_rules', 'READ_AUTOMATIONS'],
  ['conversations', 'READ_CONVERSATIONS'],
  ['contacts', 'READ_CONTACTS'],
  ['inboxes', 'READ_CHANNELS'],
  ['waha_inboxes', 'READ_CHANNELS'],
  ['agents', 'READ_TEAM'],
  ['teams', 'READ_TEAM'],
  ['campaigns', 'READ_CAMPAIGNS'],
  ['email_campaigns', 'READ_CAMPAIGNS'],
  ['whatsapp_api_campaigns', 'READ_CAMPAIGNS'],
  ['labels', 'READ_LABELS'],
];

// Cada frase fica o bastante para ser lida, sem atrasar o texto da resposta,
// que aparece no lugar dela assim que chega.
const TEMPO_DE_LER_MS = 1000;

// Num trabalho de vários minutos o Guia pode ficar sem contar nada novo. Depois
// deste tempo a tela volta a seguir os passos, para a pessoa ver que ele anda.
const TEMPO_DA_FALA_MS = 15000;

const leituraDe = sobre =>
  LEITURAS.find(
    ([caminho]) => sobre === caminho || sobre?.startsWith(`${caminho}/`)
  )?.[1] || 'READ_ACCOUNT';

// A frase do que o Guia está fazendo agora. `andamento` devolve { etapa, sobre, fala }:
// o nome da ferramenta que ele começou a usar e o que ela lê.
export const useFraseDaEtapa = andamento => {
  const { t } = useI18n();
  const frases = computed(() => ({
    READ_ACCOUNT: t('AUTONOMIA_GUIDE.STEP.READ_ACCOUNT'),
    READ_REPORTS: t('AUTONOMIA_GUIDE.STEP.READ_REPORTS'),
    READ_CONVERSATIONS: t('AUTONOMIA_GUIDE.STEP.READ_CONVERSATIONS'),
    READ_CONTACTS: t('AUTONOMIA_GUIDE.STEP.READ_CONTACTS'),
    READ_CALENDAR: t('AUTONOMIA_GUIDE.STEP.READ_CALENDAR'),
    READ_FUNNEL: t('AUTONOMIA_GUIDE.STEP.READ_FUNNEL'),
    READ_AI_AGENTS: t('AUTONOMIA_GUIDE.STEP.READ_AI_AGENTS'),
    READ_AUTOMATIONS: t('AUTONOMIA_GUIDE.STEP.READ_AUTOMATIONS'),
    READ_CHANNELS: t('AUTONOMIA_GUIDE.STEP.READ_CHANNELS'),
    READ_TEAM: t('AUTONOMIA_GUIDE.STEP.READ_TEAM'),
    READ_CAMPAIGNS: t('AUTONOMIA_GUIDE.STEP.READ_CAMPAIGNS'),
    READ_LABELS: t('AUTONOMIA_GUIDE.STEP.READ_LABELS'),
    relatorio_de_atendimento: t('AUTONOMIA_GUIDE.STEP.READ_REPORTS'),
    revisar_conversas: t('AUTONOMIA_GUIDE.STEP.REVIEW_CONVERSATIONS'),
    reconectar_whatsapp: t('AUTONOMIA_GUIDE.STEP.CHECK_WHATSAPP'),
    ler_da_central: t('AUTONOMIA_GUIDE.STEP.READ_HELP'),
    ler_anexo: t('AUTONOMIA_GUIDE.STEP.READ_ATTACHMENT'),
    ler_pagina: t('AUTONOMIA_GUIDE.STEP.READ_PAGE'),
    web_search: t('AUTONOMIA_GUIDE.STEP.SEARCH_WEB'),
    classificar_com_jev: t('AUTONOMIA_GUIDE.STEP.CLASSIFY'),
    formato_da_acao: t('AUTONOMIA_GUIDE.STEP.CHECK_FORMAT'),
    mostrar_tela: t('AUTONOMIA_GUIDE.STEP.PICK_SCREEN'),
    executar_acao: t('AUTONOMIA_GUIDE.STEP.CHANGE'),
    propor_acao: t('AUTONOMIA_GUIDE.STEP.PROPOSE'),
    planejar_tarefa: t('AUTONOMIA_GUIDE.STEP.PLAN_TASK'),
    anotar_lembranca: t('AUTONOMIA_GUIDE.STEP.REMEMBER'),
    apagar_lembranca: t('AUTONOMIA_GUIDE.STEP.FORGET'),
    juntando: t('AUTONOMIA_GUIDE.STEP.PUT_TOGETHER'),
  }));

  const falaNova = ref(true);
  let relogioDaFala = null;
  watch(
    () => andamento()?.fala,
    () => {
      falaNova.value = true;
      clearTimeout(relogioDaFala);
      relogioDaFala = setTimeout(() => {
        falaNova.value = false;
      }, TEMPO_DA_FALA_MS);
    },
    { immediate: true }
  );

  const atual = computed(() => {
    const { etapa, sobre, fala } = andamento() || {};
    // O que o próprio Guia acabou de contar vale mais do que a frase do passo (#4082).
    if (fala && (falaNova.value || !etapa)) return fala;
    if (!etapa) return t('AUTONOMIA_GUIDE.THINKING');
    const chave = etapa === 'ler_da_conta' ? leituraDe(sobre) : etapa;
    return frases.value[chave] || frases.value.READ_ACCOUNT;
  });

  const frase = ref(atual.value);
  let trocouEm = Date.now();
  let relogio = null;
  const trocar = () => {
    relogio = null;
    if (frase.value === atual.value) return;
    frase.value = atual.value;
    trocouEm = Date.now();
  };
  watch(atual, () => {
    if (relogio) return;
    const falta = TEMPO_DE_LER_MS - (Date.now() - trocouEm);
    if (falta <= 0) trocar();
    else relogio = setTimeout(trocar, falta);
  });
  onBeforeUnmount(() => {
    clearTimeout(relogio);
    clearTimeout(relogioDaFala);
  });

  return frase;
};

export default useFraseDaEtapa;
