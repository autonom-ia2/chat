import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useCanManage } from 'dashboard/composables/useCanManage';
import { CONNECTION_STATES } from '../../insuranceContract';
import { statusDaConexao } from '../conexao/statusDaConexao';
import { usePlanoDaCotacao } from '../plano/usePlanoDaCotacao';

// #3719 PR 3c — com os dias grátis guardados, criar o agente antes de conectar gasta dias sem cotar: os dias começam
// quando o agente é criado. Enquanto o Aggilizador não está pronto (com falha ele também não cota), o passo de agora é
// conectar; criar continua possível. Sem saber o estado da conexão (null), a tela não muda a ordem.
export function useConectarPrimeiro() {
  const { t } = useI18n();
  const router = useRouter();
  const canManage = useCanManage('insurance_manage');
  const { diasGuardados } = usePlanoDaCotacao();

  const conectarPrimeiro = computed(
    () =>
      canManage.value &&
      diasGuardados.value &&
      statusDaConexao.value !== null &&
      statusDaConexao.value !== CONNECTION_STATES.READY
  );
  // Sem conexão começada, quem pode vê "Conectar"; com ela no meio do caminho, sem leitura ou para quem só vê, "Ver a
  // conexão": a aba Conexão diz o estado real.
  const podeConectar = computed(
    () =>
      canManage.value &&
      statusDaConexao.value === CONNECTION_STATES.NOT_CONFIGURED
  );
  const verAConexao = computed(() =>
    t('INSURANCE.AGENTE_CRIAR.PASSOS.VER_CONEXAO')
  );
  const irParaAConexao = () =>
    router.push({
      name: 'autonomia_insurance_connections',
      query: { aba: 'conexao' },
    });

  return { conectarPrimeiro, podeConectar, verAConexao, irParaAConexao };
}
