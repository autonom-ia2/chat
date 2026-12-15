import { ref } from 'vue';
import { useAlert } from 'dashboard/composables';
import AutonomiaProspectingAPI from 'dashboard/api/autonomiaProspecting';

// #3912 PR 3 — o plano da Prospecção, lido uma vez e dividido entre a faixa (PlanoDaProspeccao) e as telas que fazem
// uma busca nova. `plano` é o do servidor (`Prospecting::PlanoController#show`), ou null: sem plano (a Prospecção
// liberada pela marca, de antes da oferta) ou ainda sem resposta. A leitura que falha deixa a página como estava: a
// faixa não aparece, e o resto da Prospecção funciona. O estado mora no módulo: a página tem um plano só.
const plano = ref(null);
// A busca recusada pela pausa pede o OK: a faixa da página o abre (quem administra) ou se mostra (quem não administra).
const pedidoDoOk = ref(0);

// `doZero` ao abrir a página: o plano de outra conta (troca de conta sem recarregar) não pode sobrar na tela.
const carregar = async ({ doZero = false } = {}) => {
  if (doZero) plano.value = null;
  try {
    const { data } = await AutonomiaProspectingAPI.plano();
    plano.value = data.payload || null;
  } catch {
    // Sem o plano, a página continua: só a faixa fica de fora.
  }
};

const atualizar = payload => {
  plano.value = { ...(plano.value || {}), ...payload };
};

const fonte = {
  plano: () => AutonomiaProspectingAPI.plano(),
  aceitar: versao => AutonomiaProspectingAPI.aceitarPlano(versao),
  parar: versao => AutonomiaProspectingAPI.pararPlano(versao),
};

const CODIGO_DA_PAUSA = 'prospecting.buscas_pausadas';

// A busca nova recusada porque o plano está em pausa (decisão 3): a frase do servidor diz o que aconteceu e o que fazer,
// e a faixa traz o OK para perto. `true` quando era a pausa (quem chamou não mostra outro erro).
export const recusadaPelaPausa = async erro => {
  const dados = erro?.response?.data;
  if (erro?.response?.status !== 402 || dados?.code !== CODIGO_DA_PAUSA) {
    return false;
  }
  useAlert(dados.error);
  await carregar();
  pedidoDoOk.value += 1;
  return true;
};

export const usePlanoDaProspeccao = () => ({
  plano,
  carregar,
  atualizar,
  pedidoDoOk,
  fonte,
});
