// Foto e nome de quem mandou pelo celular numa caixa WAHA (#1941): quem atendia na hora ou, sem
// ninguém atribuído, o rosto neutro da caixa. Null quando não é esse caso (vale o remetente).
import { computed, toValue } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { caixaDoConector } from './pele';
import { useEcoDoCelular } from './useEcoDoCelular';
import { rostoDaCaixa } from './rostoDaCaixa';

export const useRostoDoEco = (atributos, inboxId) => {
  const { t } = useI18n();
  const caixaPorId = useMapGetter('inboxes/getInbox');
  const { ehEco, autor, nomeDoAutor } = useEcoDoCelular(atributos);
  return computed(() => {
    if (!ehEco.value || !toValue(inboxId)) return null;
    const caixa = caixaPorId.value(toValue(inboxId));
    if (!caixaDoConector(caixa)) return null;
    return autor.value
      ? { name: nomeDoAutor.value, src: autor.value.thumbnail || '' }
      : rostoDaCaixa(caixa, t('CONVERSATION.NATIVE_APP'));
  });
};
