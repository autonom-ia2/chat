// O eco do WhatsApp usa o rosto da caixa, nunca o da pessoa responsável pela conversa.
import { computed, toValue } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { useEcoDoCelular } from './useEcoDoCelular';
import { rostoDaCaixa } from './rostoDaCaixa';

export const useRostoDoEco = (atributos, inboxId) => {
  const { t } = useI18n();
  const caixaPorId = useMapGetter('inboxes/getInbox');
  const { ehWhatsapp } = useEcoDoCelular(atributos, inboxId);
  return computed(() => {
    if (!ehWhatsapp.value) return null;
    const caixa = caixaPorId.value(toValue(inboxId));
    return rostoDaCaixa(
      caixa,
      t('CONVERSA_CANAL.ECO_DO_CELULAR.ENVIADA_PELO_WHATSAPP')
    );
  });
};
