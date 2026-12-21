// Foto e nome de quem mandou pelo celular numa caixa WAHA (#1941): quem atendia na hora ou, sem
// ninguém atribuído, o rosto neutro da caixa. Com a chave `eco_do_whatsapp_sem_autor` (#4025), o
// eco de qualquer caixa de WhatsApp leva o rosto da caixa, nunca o da pessoa responsável. Null
// quando não é esse caso (vale o remetente).
import { computed, toValue } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { caixaDoConector } from './pele';
import { useEcoDoCelular } from './useEcoDoCelular';
import { rostoDaCaixa } from './rostoDaCaixa';

export const useRostoDoEco = (atributos, inboxId) => {
  const { t } = useI18n();
  const caixaPorId = useMapGetter('inboxes/getInbox');
  const { ehEco, semAutor, mostraOrigem, autor, nomeDoAutor } = useEcoDoCelular(
    atributos,
    inboxId
  );
  return computed(() => {
    if (!ehEco.value) return null;
    if (semAutor.value) {
      if (!mostraOrigem.value) return null;
      return rostoDaCaixa(
        caixaPorId.value(toValue(inboxId)),
        t('CONVERSA_CANAL.ECO_DO_CELULAR.ENVIADA_PELO_WHATSAPP')
      );
    }
    if (!toValue(inboxId)) return null;
    const caixa = caixaPorId.value(toValue(inboxId));
    if (!caixaDoConector(caixa)) return null;
    return autor.value
      ? { name: nomeDoAutor.value, src: autor.value.thumbnail || '' }
      : rostoDaCaixa(caixa, t('CONVERSATION.NATIVE_APP'));
  });
};
