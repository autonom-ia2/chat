import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { lerVolta } from '../utils/voltaAoAgente';

// #4066 — no fim de trazer os seguros e de conectar o WhatsApp oficial: `{ rotulo, rota }` do agente de onde a pessoa veio
// por este `passo`, ou null (os botões de sempre). A página do agente abre na opção (`?opcao=seguro`).
export function useVoltaAoAgente(passo) {
  const { t } = useI18n();
  const conta = useRoute()?.params?.accountId;
  const volta = conta ? lerVolta({ conta, passo }) : null;
  if (!volta) return null;
  return {
    rotulo: t('AGENTS.JORNADA.SEGURO_DO_CLIENTE.VOLTAR', { nome: volta.nome }),
    rota: {
      name: 'autonomia_agent_panel',
      params: { accountId: conta, agentId: volta.id },
      query: { opcao: 'seguro' },
    },
  };
}
