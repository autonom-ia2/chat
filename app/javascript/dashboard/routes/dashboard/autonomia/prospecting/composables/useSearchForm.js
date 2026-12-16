// Formulário de nova busca: configurações da conta, envio da busca e a troca
// entre formulário e resultados. O pedido é montado pelos pedaços de cada
// frente (searchSlices/); o local tem composable próprio (useSearchLocation).
import { useI18n } from 'vue-i18n';
import AutonomiaProspectingAPI from 'dashboard/api/autonomiaProspecting';
import { useAlert } from 'dashboard/composables';
import { alertError } from './searchAlerts';
import { recusadaPelaPausa } from '../components/plano/usePlanoDaProspeccao';
import { buildSearchRequest, resetSlices } from './searchSlices';

export const useSearchForm = (
  state,
  { fetchSearches, selectSearchPayload, restoreSearchViewState }
) => {
  const { t } = useI18n();
  const {
    settings,
    form,
    defaultSearchForm,
    leads,
    isSearching,
    canSearch,
    showNewSearch,
    selectedLeadDetailId,
    selectedSearch,
  } = state;

  const fetchSettings = async () => {
    try {
      const { data } = await AutonomiaProspectingAPI.getSettings();
      settings.value = data.payload || {};
      form.value.requested_limit =
        settings.value.default_limit || form.value.requested_limit;
    } catch {
      settings.value = null;
    }
  };

  // fresh: Repetir do histórico chama o Google de novo, sem cache, como no Orth.
  const submitSearch = async ({ fresh = false } = {}) => {
    if (!canSearch.value) return;

    isSearching.value = true;
    // #3912 PR 3: a busca recusada pela pausa devolve a lista que estava na tela (nada foi buscado).
    const anteriores = leads.value;
    leads.value = [];

    try {
      const request = buildSearchRequest(state);
      const { data } = await AutonomiaProspectingAPI.createSearch(
        fresh ? { ...request, fresh: true } : request
      );

      const payload = data.payload || {};
      await fetchSearches({ page: 1 });
      await selectSearchPayload(payload);
      showNewSearch.value = false;
      // O Google falhou numa página seguinte: a busca ficou com o que chegou.
      if (payload.search?.summary?.partial_results) {
        useAlert(t('PROSPECTING.SEARCH.PARTIAL_RESULTS'));
      }
    } catch (e) {
      // #3912 PR 3: na pausa do plano, a faixa leva ao OK, e o OK faz esta busca.
      if (
        await recusadaPelaPausa(e, { repetir: () => submitSearch({ fresh }) })
      ) {
        leads.value = anteriores;
      } else {
        alertError(e, t('PROSPECTING.ERRORS.CREATE_SEARCH'));
      }
    } finally {
      isSearching.value = false;
    }
  };

  const toggleNewSearch = () => {
    selectedLeadDetailId.value = null;
    const nextValue = !showNewSearch.value;
    showNewSearch.value = nextValue;

    if (nextValue) {
      form.value = defaultSearchForm();
      resetSlices(state);
      return;
    }

    if (selectedSearch.value) {
      restoreSearchViewState(selectedSearch.value);
    }
  };

  return {
    fetchSettings,
    submitSearch,
    toggleNewSearch,
  };
};
