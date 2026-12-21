// A marca de eco é compartilhada com outros canais; só a caixa identifica o WhatsApp.
import { computed, toValue } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import { ehEcoDoCelular, ehEcoDoWhatsapp } from './ecoDoCelular';

export const useEcoDoCelular = (atributos, inboxId) => {
  const caixaPorId = useMapGetter('inboxes/getInbox');
  const ehEco = computed(() => ehEcoDoCelular(toValue(atributos)));
  const ehWhatsapp = computed(
    () =>
      ehEco.value &&
      ehEcoDoWhatsapp(toValue(atributos), caixaPorId.value(toValue(inboxId)))
  );
  return { ehEco, ehWhatsapp };
};
