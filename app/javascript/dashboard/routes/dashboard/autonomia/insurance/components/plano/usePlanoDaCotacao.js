import { computed, ref } from 'vue';
import AutonomiaInsuranceAPI from 'dashboard/api/autonomiaInsurance';
import { SITUACAO } from '../../../agentes/utils/planoDoContratado';

// #3719 PR 3c — o plano do Agente de Cotação na página Cotação, lido uma vez e dividido entre a faixa, o topo (o agente
// em pausa pelo plano) e a janela da cobrança. `plano` é o do servidor (`Insurance::PlanoController#show`), ou null:
// sem plano (a Cotação liberada pela marca, de antes da oferta) ou ainda sem resposta. A leitura que falha deixa a
// página como estava: a faixa não aparece, e o resto da Cotação funciona.
//
// A suspensão (o bloqueio do super admin) vem da conta (`autonomia_insurance_bloqueada`, vale também sem plano): a
// página a informa (`marcarBloqueada`). O estado mora no módulo: a página tem um plano só.
const plano = ref(null);
const bloqueada = ref(false);
// O OK tocado na pausa (#3807): o cartão do topo some e a faixa de baixo nasce de novo. É ela que diz, uma vez, que o
// agente voltou a atender, em vez de cair direto na linha discreta.
const voltou = ref(false);

const pausadoPeloPlano = computed(
  () => plano.value?.situacao === SITUACAO.PAUSADO
);
// O agente não cota agora por causa do plano ou da suspensão: o topo diz "em pausa" e o aviso fica no topo.
export const paradoPeloPlano = computed(
  () => bloqueada.value || pausadoPeloPlano.value
);
// O plano começou ("Quero testar grátis") e o agente ainda não existe: os dias grátis estão guardados.
const diasGuardados = computed(
  () => Boolean(plano.value) && plano.value.agente_criado === false
);

// `doZero` ao abrir a página: o estado mora no módulo, e o plano de outra conta (troca de conta sem recarregar) não pode
// sobrar na tela. Reler com a página aberta (o agente acabou de nascer) mantém a faixa até a resposta.
const carregar = async ({ doZero = false } = {}) => {
  if (doZero) plano.value = null;
  voltou.value = false;
  try {
    const { data } = await AutonomiaInsuranceAPI.plano();
    plano.value = data.payload || null;
  } catch {
    // Sem o plano, a página continua: só a faixa fica de fora.
  }
};

// O aceite e a parada devolvem o estado da cobrança, sem `agente_criado` nem `bloqueada`: o que já se sabia fica.
// `senha_recusada` só vem quando vale: sem ela na resposta, a senha voltou, e o cartão para de pedir a senha nova.
const atualizar = payload => {
  voltou.value =
    plano.value?.situacao === SITUACAO.PAUSADO &&
    payload.situacao !== SITUACAO.PAUSADO;
  plano.value = { ...(plano.value || {}), senha_recusada: false, ...payload };
};

const marcarBloqueada = valor => {
  bloqueada.value = valor === true;
};

const fonte = {
  plano: () => AutonomiaInsuranceAPI.plano(),
  aceitar: versao => AutonomiaInsuranceAPI.aceitarPlano(versao),
  parar: versao => AutonomiaInsuranceAPI.pararPlano(versao),
};

export const usePlanoDaCotacao = () => ({
  plano,
  carregar,
  atualizar,
  marcarBloqueada,
  bloqueada,
  pausadoPeloPlano,
  paradoPeloPlano,
  diasGuardados,
  voltou,
  fonte,
});
