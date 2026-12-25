import { computed, ref } from 'vue';
import CrmKanbanAPI from 'dashboard/api/crmKanban';
import {
  ETAPA_DESLIGADA,
  ETAPA_IGUAL,
  ETAPA_PROPRIA,
  PREFIXO_IA,
  ehAgente,
  etapaLigada,
  faltaPessoa,
  modoDaEtapa,
} from './passagem';

// #1385: a mesma configuração da tela antiga (Crm::Ai::SettingsUpdater), arrumada para quem não é técnico.
// O contrato com o back-end não muda: ai_settings.handoff (regra do funil) e stage_handoff (regra de cada etapa).
const ESPERA_PADRAO_SEGUNDOS = 900;
const SELETORES = ['round_robin', 'direct'];
const FLUXOS = ['r2_direct', 'r3_invite'];
const DESTINOS = ['inbox', 'user'];
// #1593: no servidor, "A mesma pessoa" apontando um agente de IA é pool_type 'ai_agent' + o id do agente. Na tela ele
// fica em "A mesma pessoa" (pool_type 'user') com o valor "ia:<id>", junto das pessoas.
const AGENTE_NO_SERVIDOR = 'ai_agent';
const SE_NINGUEM = ['renotify', 'escalate'];

const idPositivo = valor => {
  const numero = Number(valor);
  return Number.isInteger(numero) && numero > 0 ? numero : null;
};

const daLista = (lista, valor, padrao) =>
  lista.includes(valor) ? valor : padrao;

const destinoDoServidor = handoff => {
  const id = idPositivo(handoff?.pool_id);
  if (handoff?.pool_type === AGENTE_NO_SERVIDOR) {
    return id
      ? { pool_type: 'user', pool_id: `${PREFIXO_IA}${id}` }
      : { pool_type: 'user', pool_id: null };
  }
  return {
    pool_type: daLista(DESTINOS, handoff?.pool_type, 'inbox'),
    pool_id: id,
  };
};

// Só "A mesma pessoa" leva o agente; com "Alguém da equipe" o "ia:<id>" que ficou guardado sai.
export const regraParaServidor = regra => {
  if (!ehAgente(regra.pool_id)) return regra;
  if (regra.pool_type !== 'user') return { ...regra, pool_id: null };
  return {
    ...regra,
    pool_type: AGENTE_NO_SERVIDOR,
    pool_id: idPositivo(String(regra.pool_id).slice(PREFIXO_IA.length)),
  };
};

export const regraDoServidor = handoff => ({
  enabled: handoff?.enabled === true,
  mode: daLista(SELETORES, handoff?.mode, 'round_robin'),
  handoff_mode: daLista(FLUXOS, handoff?.handoff_mode, 'r2_direct'),
  trigger: handoff?.trigger || '',
  prefer_online: handoff?.prefer_online !== false,
  pickup_threshold_seconds:
    Number(handoff?.pickup_threshold_seconds) > 0
      ? Math.round(Number(handoff.pickup_threshold_seconds))
      : ESPERA_PADRAO_SEGUNDOS,
  escalation_user_id: idPositivo(handoff?.escalation_user_id),
  ...destinoDoServidor(handoff),
  escalation_action: daLista(
    SE_NINGUEM,
    handoff?.escalation_action,
    'renotify'
  ),
});

// O que vai para stage_handoff: "igual" apaga a regra da etapa (custom:false); "desligada" grava a regra do funil
// com enabled:false, para a etapa não herdar o liga/desliga do funil.
const etapaParaServidor = (etapa, regraDoFunil) => {
  if (etapa.modo === ETAPA_IGUAL) return { custom: false };
  if (etapa.modo === ETAPA_DESLIGADA) {
    return { custom: true, ...regraParaServidor(regraDoFunil), enabled: false };
  }
  return {
    custom: true,
    ...regraParaServidor(etapa.regra),
    enabled: true,
  };
};

// As caixas do funil e a equipe (quem está nelas) vêm junto do ai_settings (Crm::Ai::SettingsPresenter): quem tem só a
// permissão de IA do CRM não pode abrir a lista de caixas do funil nem a de membros da caixa.
const equipeDoServidor = lista =>
  (lista || []).map(pessoa => ({ id: pessoa.id, name: pessoa.name }));

// `ligaIaJunto` (#4255): quem veio da conferência de um canal quer que a equipe seja chamada, e a regra não chama
// ninguém com a IA do funil desligada. Ligar a regra liga a IA junto, sem começar a escrever ao cliente, como em
// Crm::Entrega::EscolherQuemRecebe; mudar ou desligar uma regra não mexe na IA. Com automação de etapa no funil, a
// pessoa decide lá.
export function usePassagem({ ligaIaJunto = false } = {}) {
  const carregando = ref(false);
  const falhou = ref(false);
  const salvando = ref(false);
  const salvoAgora = ref(false);
  const funis = ref([]);
  const caixas = ref([]);
  const equipe = ref([]);
  const iaDoFunilLigada = ref(true);
  const automacaoLigada = ref(false);
  const ligaIaAoSalvar = computed(
    () => ligaIaJunto && !iaDoFunilLigada.value && !automacaoLigada.value
  );
  // #1593: os agentes de IA das caixas do funil (só com a Fase 2 dos Agentes; sem ela o servidor não manda a lista).
  const agentesIa = ref([]);
  // #1140: em cada caixa do funil, quem pode receber (a regra do motor de entrega, do servidor).
  const recebemPorCaixa = ref([]);
  const regra = ref(regraDoServidor({}));
  const etapas = ref([]);
  const original = ref('');
  let copias = [];

  const estado = () =>
    JSON.stringify({ regra: regra.value, etapas: etapas.value });
  const alterado = computed(
    () => !carregando.value && original.value !== estado()
  );

  // Trocar de funil com a leitura anterior em voo: a resposta velha é descartada, para o Salvar não gravar as regras de
  // um funil no outro.
  let pedido = null;
  const carregar = async funilId => {
    pedido = funilId;
    carregando.value = true;
    falhou.value = false;
    salvoAgora.value = false;
    copias = [];
    try {
      const [ajustes, listaDeFunis] = await Promise.all([
        CrmKanbanAPI.getAiSettings(funilId, { quemRecebe: true }),
        CrmKanbanAPI.getPipelines(),
      ]);
      if (funilId !== pedido) return;
      const dados = ajustes.data.payload || {};
      funis.value = listaDeFunis.data.payload || [];
      caixas.value = dados.inboxes || [];
      equipe.value = equipeDoServidor(dados.team);
      iaDoFunilLigada.value = dados.enabled !== false;
      automacaoLigada.value = dados.automacao_ligada === true;
      agentesIa.value = dados.ai_agents || [];
      recebemPorCaixa.value = dados.recebem_por_caixa || [];
      regra.value = regraDoServidor(dados.handoff);
      etapas.value = (dados.stages || []).map(etapa => ({
        id: etapa.id,
        nome: etapa.name,
        modo: modoDaEtapa(etapa),
        regra: { ...regraDoServidor(etapa.handoff), enabled: true },
      }));
      original.value = estado();
    } catch {
      if (funilId === pedido) falhou.value = true;
    } finally {
      if (funilId === pedido) carregando.value = false;
    }
  };

  const regrasIncompletas = computed(() => {
    const faltas = faltaPessoa(regra.value) ? ['funil'] : [];
    etapas.value.forEach(etapa => {
      if (etapa.modo === ETAPA_PROPRIA && faltaPessoa(etapa.regra)) {
        faltas.push(etapa.id);
      }
    });
    return faltas;
  });

  // O que a pessoa acabou de ligar, comparado com o que está salvo. Etapa que já chamava a equipe e só mudou de regra
  // não conta.
  const oQueLigou = () => {
    const salvo = JSON.parse(original.value);
    const chamavam = salvo.etapas
      .filter(etapa => etapaLigada(etapa, salvo.regra))
      .map(({ id }) => id);
    const regraLigou = regra.value.enabled && !salvo.regra.enabled;
    return {
      regraLigou,
      algoLigou:
        regraLigou ||
        etapas.value.some(
          etapa =>
            etapaLigada(etapa, regra.value) && !chamavam.includes(etapa.id)
        ),
    };
  };

  // `ligarIa`: a pessoa tocou em "Ligar a IA do funil".
  const salvar = async (funilId, { ligarIa = false } = {}) => {
    salvando.value = true;
    salvoAgora.value = false;
    const { regraLigou, algoLigou } = oQueLigou();
    const comIa = ligaIaAoSalvar.value && (ligarIa || algoLigou);
    // Com todas as etapas em "Não chamar ninguém", a regra ligada não chamaria ninguém: elas voltam a segui-la.
    const soltaEtapas =
      ligaIaJunto &&
      regra.value.enabled &&
      (regraLigou || ligarIa) &&
      etapas.value.every(etapa => etapa.modo === ETAPA_DESLIGADA);
    const etapasNovas = soltaEtapas
      ? etapas.value.map(etapa => ({ ...etapa, modo: ETAPA_IGUAL }))
      : etapas.value;
    try {
      const stageHandoff = Object.fromEntries(
        etapasNovas.map(etapa => [
          etapa.id,
          etapaParaServidor(etapa, regra.value),
        ])
      );
      await CrmKanbanAPI.updateAiSettings(funilId, {
        ai_settings: {
          ...(comIa ? { enabled: true, callback_mode: 'reminder' } : {}),
          handoff: regraParaServidor(regra.value),
        },
        stage_handoff: stageHandoff,
      });
      if (comIa) iaDoFunilLigada.value = true;
      etapas.value = etapasNovas;
      original.value = estado();
      salvoAgora.value = true;
      return true;
    } catch {
      return false;
    } finally {
      salvando.value = false;
    }
  };

  const voltarPara = texto => {
    const anterior = JSON.parse(texto);
    regra.value = anterior.regra;
    etapas.value = anterior.etapas;
  };

  // Uma cópia ao abrir cada tela de detalhe: "Cancelar" volta para ela; "Salvar" grava e a descarta.
  const guardarCopia = () => {
    copias = [...copias, estado()];
  };
  const descartarCopia = () => {
    copias = copias.slice(0, -1);
  };
  const restaurarCopia = () => {
    const ultima = copias.at(-1);
    descartarCopia();
    if (ultima) voltarPara(ultima);
  };

  return {
    carregando,
    falhou,
    salvando,
    salvoAgora,
    funis,
    caixas,
    equipe,
    iaDoFunilLigada,
    ligaIaAoSalvar,
    agentesIa,
    recebemPorCaixa,
    regra,
    etapas,
    alterado,
    regrasIncompletas,
    carregar,
    salvar,
    guardarCopia,
    descartarCopia,
    restaurarCopia,
  };
}
