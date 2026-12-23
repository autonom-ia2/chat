// #4009 — "Pessoa próxima" (a opção, a pergunta na conversa e o selo) pede a chave própria da conta e a de
// "Este contato é", como no servidor (Crm::Relacao.proxima_ligada?).
import { computed } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { useRelacaoLigada } from './useRelacaoLigada';

export function useProximaLigada() {
  const relacaoLigada = useRelacaoLigada();
  const contaId = useMapGetter('getCurrentAccountId');
  const chaveLigada = useMapGetter('accounts/isFeatureEnabledonAccount');
  return computed(() =>
    Boolean(
      relacaoLigada.value &&
        chaveLigada.value(contaId.value, FEATURE_FLAGS.AGENTE_SABE_QUEM_FALA)
    )
  );
}
