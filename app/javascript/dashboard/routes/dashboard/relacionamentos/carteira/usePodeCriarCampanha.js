import { computed } from 'vue';
import { useAccount } from 'dashboard/composables/useAccount';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import {
  isCampaignImportEnabled,
  isCampaignJourneyEnabled,
} from 'dashboard/routes/dashboard/campaigns/journey/campaignJourney.routes';

const QUEM_CRIA_CAMPANHA = ['administrator', 'campaign_manage'];

// #4144 — quem vê "Criar campanha" no grupo: a regra da rota da campanha nova
// (campaigns/journey/campaignJourney.routes.js) e do servidor
// (CampaignImportPolicy). Esconder é só conforto; quem decide é o servidor.
export const usePodeCriarCampanha = () => {
  const { isCloudFeatureEnabled } = useAccount();
  const { checkPermissions } = usePolicy();
  return computed(
    () =>
      isCampaignJourneyEnabled() &&
      isCampaignImportEnabled() &&
      isCloudFeatureEnabled(FEATURE_FLAGS.CAMPAIGNS) &&
      checkPermissions(QUEM_CRIA_CAMPANHA)
  );
};
