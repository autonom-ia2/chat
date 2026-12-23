import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import AutonomiaGuideAPI from 'dashboard/api/autonomiaGuide';
import {
  useAutonomiaGuideStore,
  motivoUtilizavel,
} from 'dashboard/store/modules/autonomiaGuide';
import { avisarContaMudou } from './contaMudou';

// Estados em que a ação está parada e pode (re)começar. "cancelada" entra aqui
// de propósito: "Agora não" não destrói nada — nada foi executado —, e deixá-lo
// definitivo obrigava a pessoa a reescrever a pergunta inteira só para voltar
// atrás. O texto de cancelamento continua visível, então o cartão não finge que
// o clique não aconteceu.
const ESTADOS_PARADOS = ['aguardando', 'cancelada'];

const podeConfirmar = estado => ESTADOS_PARADOS.includes(estado);
const mostraBotoes = estado => podeConfirmar(estado) || estado === 'executando';

// O cartão da ação que pede confirmação (#4084): o que ele mostra em cada estado
// e a execução. `aoConfirmar` recebe o nome da ação feita.
export function useAcaoDoGuia({ aoConfirmar }) {
  const { t } = useI18n();
  const accountId = useMapGetter('getCurrentAccountId');
  const store = useAutonomiaGuideStore();

  // O cartão da ação é o único lugar onde o desfecho aparece. Quando ele já não
  // existe — a pessoa trocou de conta ou clicou em "Nova conversa" durante os
  // segundos da execução —, a ação JÁ rodou no servidor e o resultado não pode
  // simplesmente sumir: vira alerta.
  const entregarDesfecho = ({ conta, id, estado, resultado, avisoSeSumiu }) => {
    const mesmaConta = accountId.value === conta;
    if (mesmaConta && store.marcarAcao(id, estado, resultado)) return;
    useAlert(avisoSeSumiu);
  };

  // A execução acontece aqui, e só aqui: depois de a pessoa ler a descrição e
  // clicar em confirmar. O backend recusa de novo o que estiver fora do catálogo.
  const confirmarAcao = async item => {
    // Porta de entrada única: `marcarAcao` muda o estado de forma síncrona, então
    // o segundo clique de um duplo-clique já encontra 'executando' e volta sem
    // disparar um segundo POST. Antes, dois cliques criavam dois registros.
    if (!podeConfirmar(item.acaoEstado)) return;
    // Mesma proteção de conta que o chat tem: a resposta pode levar segundos, e
    // o desfecho não pode cair na conversa de outra conta.
    const conta = accountId.value;
    store.marcarAcao(item.id, 'executando');
    try {
      const { data } = await AutonomiaGuideAPI.executarAcao({
        acao: item.acao.nome,
        dados: item.acao.dados,
        pedidoId: item.pedidoId,
      });
      avisarContaMudou([item.acao.nome]);
      entregarDesfecho({
        conta,
        id: item.id,
        estado: 'feita',
        resultado: data.mensagem,
        avisoSeSumiu: t('AUTONOMIA_GUIDE.ACTION.LOST'),
      });
      aoConfirmar(item.acao.nome);
    } catch (error) {
      // #861 — já foi feita em outra aba ou aparelho: o servidor não repete e
      // devolve o resultado guardado. O cartão mostra feita, sem botões.
      const corpo = error?.response?.data;
      if (corpo?.acao_estado === 'feita') {
        entregarDesfecho({
          conta,
          id: item.id,
          estado: 'feita',
          resultado: corpo.mensagem,
          avisoSeSumiu: t('AUTONOMIA_GUIDE.ACTION.LOST'),
        });
        // Feita em outra aba também mudou o registro: a tela que o mostra relê.
        avisarContaMudou([item.acao.nome]);
        aoConfirmar(item.acao.nome);
        return;
      }
      const texto =
        motivoUtilizavel(corpo?.error) ||
        t('AUTONOMIA_GUIDE.ACTION.FAILED_GENERIC');
      entregarDesfecho({
        conta,
        id: item.id,
        estado: 'falhou',
        resultado: texto,
        // Aqui a ação não rodou, então o aviso é o próprio motivo da falha —
        // dizer "executou mas você saiu" seria mentira.
        avisoSeSumiu: texto,
      });
    }
  };

  return { mostraBotoes, confirmarAcao };
}
