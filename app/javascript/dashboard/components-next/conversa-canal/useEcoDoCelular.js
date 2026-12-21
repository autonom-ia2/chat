// O eco do celular (#1941) visto por um balão. Chave da conta desligada: quem estava atribuído
// quando chegou. Ligada (#4025): o eco numa caixa de WhatsApp mostra só a origem, sem autor. As
// regras ficam em ecoDoCelular.js; aqui só os stores (agentes, caixas e a chave da conta).
import { computed, toValue } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import {
  autorDoEco,
  ehEcoDoCelular,
  ehEcoDoWhatsapp,
  nomeDoAgente,
} from './ecoDoCelular';

export const useEcoSemAutor = () => {
  const contaId = useMapGetter('getCurrentAccountId');
  const chaveLigada = useMapGetter('accounts/isFeatureEnabledonAccount');
  return computed(() =>
    Boolean(
      chaveLigada.value?.(
        contaId.value,
        FEATURE_FLAGS.ECO_DO_WHATSAPP_SEM_AUTOR
      )
    )
  );
};

export const useEcoDoCelular = (atributos, inboxId) => {
  const agentePorId = useMapGetter('agents/getAgentById');
  const caixaPorId = useMapGetter('inboxes/getInbox');
  const semAutor = useEcoSemAutor();
  const ehEco = computed(() => ehEcoDoCelular(toValue(atributos)));
  // A chave só é lida no eco: sem eco, nada do store é tocado (como antes do #4025).
  // Chave ligada e eco numa caixa de WhatsApp: "Enviado pelo WhatsApp", sem autor.
  const mostraOrigem = computed(
    () =>
      ehEco.value &&
      semAutor.value &&
      ehEcoDoWhatsapp(toValue(atributos), caixaPorId.value?.(toValue(inboxId)))
  );
  // Chave desligada: quem estava atribuído quando chegou (#1941).
  const autor = computed(() =>
    !ehEco.value || semAutor.value
      ? null
      : autorDoEco(toValue(atributos), id => agentePorId.value?.(id))
  );
  const nomeDoAutor = computed(() => nomeDoAgente(autor.value));
  return { ehEco, semAutor, mostraOrigem, autor, nomeDoAutor };
};
