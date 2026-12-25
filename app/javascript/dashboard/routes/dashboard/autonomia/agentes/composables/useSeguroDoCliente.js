import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { ehWhatsappDoCelular } from 'dashboard/helper/inbox';
import {
  getUserPermissions,
  hasPermissions,
} from 'dashboard/helper/permissionsHelper';
import { QUEM_TRAZ_LISTA } from 'dashboard/routes/dashboard/relacionamentos/trazer/quemTraz';
import { conexaoDoCanal } from 'dashboard/routes/dashboard/settings/inbox/canais/conectar/conexaoDoCanal';
import { esquecerVoltaAoGuia } from 'dashboard/routes/dashboard/settings/inbox/canais/conectar/fimDaJornada';
import { usePermissoesDaJornada } from './usePermissoesDaJornada';
import { DO_AGENTE, guardarVolta } from '../utils/voltaAoAgente';
import {
  CHAVE_DO_SEGURO,
  FALTA,
  comOndeAtende,
  oQueFalta,
} from '../utils/seguroDoCliente';

// #4066 — liga e desliga a opção, e diz o passo que falta. O interruptor muda na hora e volta se não salvar.
// `seguro` é null quando a opção não existe para este agente: nada aparece.
export function useSeguroDoCliente(agente, { aoMudar = () => {} } = {}) {
  const { t } = useI18n();
  const store = useStore();
  const router = useRouter();
  const usuario = useMapGetter('getCurrentUser');
  const contaId = useMapGetter('getCurrentAccountId');
  const { podeConectarCanal } = usePermissoesDaJornada();
  const caixas = useMapGetter('inboxes/getInboxes');
  const pedido = ref(null);

  const caixaDo = canal => caixas.value?.find(({ id }) => id === canal.id);
  // A caixa que não veio na lista (ainda carregando, ou que a pessoa não vê) não é dada por desconectada.
  const conectado = canal => {
    const caixa = caixaDo(canal);
    return !caixa || conexaoDoCanal(caixa) === 'conectado';
  };
  const seguro = computed(() => {
    const lido = agente.value?.seguro_do_cliente;
    return lido
      ? {
          ...comOndeAtende(lido, conectado),
          ligado: pedido.value ?? lido.ligado,
        }
      : null;
  });
  const falta = computed(() => oQueFalta(seguro.value));
  const podeTrazer = computed(() =>
    hasPermissions(
      QUEM_TRAZ_LISTA,
      getUserPermissions(usuario.value, contaId.value)
    )
  );
  // Quem não pode dar o passo não vê botão que não abre.
  const podeResolver = computed(
    () =>
      ({
        [FALTA.SEGUROS]: podeTrazer.value,
        [FALTA.CONECTAR]: podeConectarCanal.value,
        [FALTA.RECONECTAR]: podeConectarCanal.value,
      })[falta.value] ?? true
  );

  const alternar = async ligar => {
    if (pedido.value !== null) return;
    pedido.value = ligar;
    try {
      await store.dispatch('autonomiaAgents/update', {
        id: agente.value.id,
        config: { [CHAVE_DO_SEGURO]: ligar },
      });
      aoMudar();
    } catch {
      useAlert(t('AGENTS.JORNADA.SEGURO_DO_CLIENTE.NAO_SALVOU'));
    } finally {
      pedido.value = null;
    }
  };

  // Onde o canal volta a funcionar: a tela dele, como no aviso da lista de canais (useConsertoDoCanal). O do celular abre no QR
  // Code; o oficial, no pedido de entrar de novo com o Facebook.
  const rotaDaConexao = () => {
    const { id } = seguro.value.atende_no;
    const doCelular = ehWhatsappDoCelular(caixaDo({ id }));
    return {
      name: 'settings_inbox_show',
      params: { inboxId: id, ...(doCelular ? { tab: 'connection' } : {}) },
      query: DO_AGENTE,
    };
  };

  // Trazer os seguros e conectar um canal são telas de fora; colocar o agente no canal é da página dele. Conectar abre o
  // Adicionar canal, com o WhatsApp do celular e o oficial lado a lado.
  const irResolver = () => {
    const trazer = falta.value === FALTA.SEGUROS;
    // Quem antes conectava pelos Primeiros passos e desistiu agora termina no agente, e não neles (#4087).
    esquecerVoltaAoGuia();
    guardarVolta({
      conta: contaId.value,
      passo: trazer ? FALTA.SEGUROS : FALTA.CONECTAR,
      id: agente.value.id,
      nome: agente.value.name,
    });
    if (trazer) {
      router.push({ name: 'relacionamentos_trazer' });
    } else if (falta.value === FALTA.CONECTAR) {
      router.push({ name: 'settings_inbox_new', query: DO_AGENTE });
    } else if (falta.value === FALTA.RECONECTAR) {
      router.push(rotaDaConexao());
    }
  };

  return { seguro, falta, podeResolver, alternar, irResolver };
}
