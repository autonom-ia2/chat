import { ref } from 'vue';
import { useAlert } from 'dashboard/composables';
import AutonomiaProspectingAPI from 'dashboard/api/autonomiaProspecting';
import {
  SITUACAO,
  mostraFaixa,
} from '../../../agentes/utils/planoDoContratado';

// #3912 PR 3 — o plano da Prospecção, lido uma vez e dividido entre a faixa (PlanoDaProspeccao) e as telas que fazem
// uma busca nova. `plano` é o do servidor (`Prospecting::PlanoController#show`), ou null: sem plano (a Prospecção
// liberada pela marca, de antes da oferta) ou ainda sem resposta. A leitura que falha deixa a página como estava: a
// faixa não aparece, e o resto da Prospecção funciona. O estado mora no módulo: a página tem um plano só.
const plano = ref(null);
// A busca recusada pela pausa pede o OK: a faixa da página o abre (quem administra) ou se mostra (quem não administra).
const pedidoDoOk = ref(0);
// Onde a faixa fica na página: no alto, ou no fim quando, ao abrir a página, ela é só a linha discreta de quem já paga
// (o preço não é a primeira linha da página todo dia). Decidido ao abrir, para a faixa não pular de lugar depois de um
// toque; a busca recusada a traz para o alto.
const lugar = ref('alto');

// As faixas que atendem o pedido do OK, e a busca recusada que o OK faz na hora (quem chamou a passa).
let ouvintes = 0;
let repetirDepois = null;

// A conta do plano na tela: o de outra conta (troca de conta sem recarregar) não pode sobrar. Na mesma conta, a página
// nova mostra o plano que já tinha enquanto relê, sem a faixa piscar. Só a resposta da leitura mais nova vale: duas
// leituras ao mesmo tempo (a da página e a da busca recusada) não deixam a mais velha por cima.
let contaDoPlano = null;
let leitura = 0;

const soOPrecoDoMes = atual =>
  atual?.situacao === SITUACAO.PAGANDO && !atual.parada;

// `abrindo`: a leitura da página que abriu, que decide o lugar da faixa.
const carregar = async ({ abrindo = false } = {}) => {
  const conta = AutonomiaProspectingAPI.accountIdFromRoute;
  if (conta !== contaDoPlano) {
    plano.value = null;
    repetirDepois = null;
  }
  contaDoPlano = conta;
  leitura += 1;
  const minha = leitura;
  try {
    const { data } = await AutonomiaProspectingAPI.plano();
    if (minha !== leitura) return;
    plano.value = data.payload || null;
    if (abrindo) lugar.value = soOPrecoDoMes(plano.value) ? 'fim' : 'alto';
  } catch {
    // Sem o plano, a página continua: só a faixa fica de fora.
  }
};

// O plano depois de um toque na janela. Com o OK dado depois de uma busca recusada, a busca sai na hora: o objetivo da
// pessoa era a lista de empresas, não o OK.
const atualizar = payload => {
  // A leitura que saiu antes do toque traz o plano de antes: ela não fica por cima deste.
  leitura += 1;
  plano.value = { ...(plano.value || {}), ...payload };
  if (repetirDepois && plano.value.situacao !== SITUACAO.PAUSADO) {
    const repetir = repetirDepois;
    repetirDepois = null;
    repetir();
  }
};

const ouvir = () => {
  ouvintes += 1;
};

const deixarDeOuvir = () => {
  ouvintes -= 1;
  if (!ouvintes) repetirDepois = null;
};

const fonte = {
  plano: () => AutonomiaProspectingAPI.plano(),
  aceitar: versao => AutonomiaProspectingAPI.aceitarPlano(versao),
  parar: versao => AutonomiaProspectingAPI.pararPlano(versao),
};

const CODIGO_DA_PAUSA = 'prospecting.buscas_pausadas';

// A busca nova recusada porque o plano está em pausa (decisão 3). A faixa da página leva ao OK: quem administra vê a
// janela, que diz que a busca não foi feita; quem não administra é levado até a faixa. Sem faixa para isso, a frase do
// servidor diz o que aconteceu e o que fazer. `repetir`: a busca recusada, que o OK faz na hora. `true` quando era a
// pausa (quem chamou não mostra outro erro).
export const recusadaPelaPausa = async (erro, { repetir = null } = {}) => {
  const dados = erro?.response?.data;
  if (erro?.response?.status !== 402 || dados?.code !== CODIGO_DA_PAUSA) {
    return false;
  }
  repetirDepois = repetir;
  await carregar();
  if (!ouvintes || !mostraFaixa(plano.value)) {
    useAlert(dados.error);
    return true;
  }
  lugar.value = 'alto';
  pedidoDoOk.value += 1;
  return true;
};

// A busca recusada só sai com o OK dado na janela que a recusa abriu: a janela fechou sem ele, ou quem viu a recusa não
// pode dar o OK, e a busca guardada é esquecida (um OK dado depois, pela faixa, não faz uma busca que ela não pediu).
const esquecerBusca = () => {
  repetirDepois = null;
};

export const usePlanoDaProspeccao = () => ({
  plano,
  carregar,
  atualizar,
  pedidoDoOk,
  lugar,
  ouvir,
  deixarDeOuvir,
  esquecerBusca,
  fonte,
});
