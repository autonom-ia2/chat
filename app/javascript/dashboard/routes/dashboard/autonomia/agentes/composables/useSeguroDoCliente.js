import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import {
  getUserPermissions,
  hasPermissions,
} from 'dashboard/helper/permissionsHelper';
import { QUEM_TRAZ_LISTA } from 'dashboard/routes/dashboard/relacionamentos/trazer/quemTraz';
import { usePermissoesDaJornada } from './usePermissoesDaJornada';
import { guardarVolta } from '../utils/voltaAoAgente';
import { CHAVE_DO_SEGURO, FALTA, oQueFalta } from '../utils/seguroDoCliente';

// #4066 — liga e desliga a opção, e diz o passo que falta. O interruptor muda na hora e volta se não salvar.
// `seguro` é null quando a opção não existe para este agente: nada aparece.
export function useSeguroDoCliente(agente, { aoMudar = () => {} } = {}) {
  const { t } = useI18n();
  const store = useStore();
  const router = useRouter();
  const usuario = useMapGetter('getCurrentUser');
  const contaId = useMapGetter('getCurrentAccountId');
  const { podeConectarCanal } = usePermissoesDaJornada();
  const { isMetaInboxCreationDisabled } = useAccount();
  const pedido = ref(null);

  const seguro = computed(() => {
    const lido = agente.value?.seguro_do_cliente;
    return lido ? { ...lido, ligado: pedido.value ?? lido.ligado } : null;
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

  // Trazer os seguros e conectar o WhatsApp são telas de fora; colocar o agente no canal é da página dele. O endereço do
  // WhatsApp oficial é o do cartão do Adicionar canal (AdicionarCanalPage).
  const irResolver = () => {
    guardarVolta({
      conta: contaId.value,
      passo: falta.value,
      id: agente.value.id,
      nome: agente.value.name,
    });
    if (falta.value === FALTA.SEGUROS) {
      router.push({ name: 'relacionamentos_trazer' });
    } else if (falta.value === FALTA.CONECTAR) {
      router.push({
        name: 'settings_inboxes_page_channel',
        params: { sub_page: 'whatsapp' },
        query: {
          provider: isMetaInboxCreationDisabled.value
            ? 'whatsapp_manual'
            : 'whatsapp',
        },
      });
    }
  };

  return { seguro, falta, podeResolver, alternar, irResolver };
}
