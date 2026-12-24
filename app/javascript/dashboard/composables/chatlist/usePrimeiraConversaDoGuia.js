// #4087: o Guia trouxe a pessoa até a lista atrás de uma conversa ("é aqui" em `conversations-list`). Se a aba aberta
// está vazia e outra tem conversa, a lista abre nela, uma vez só; se nenhuma tem, a lista diz como fazer a primeira chegar.
import { computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useGuideHighlight } from 'dashboard/store/modules/guideHighlight';
import { INBOX_TYPES, tipoDoIconeDaCaixa } from 'dashboard/helper/inbox';

// `semAbas`: a lista está filtrada (pasta, busca, link) e não mostra as abas.
export const usePrimeiraConversaDoGuia = ({
  listaVazia,
  abas,
  semAbas,
  abaAtiva,
  caixas,
  abrirAba,
}) => {
  const { t } = useI18n();
  const { state } = useGuideHighlight();
  let aberta = null;

  const procurando = computed(
    () => state.anchor === 'conversations-list' && listaVazia.value
  );
  const nenhumaConversa = computed(
    () => listaVazia.value && !abas.value.some(aba => aba.count > 0)
  );
  const abaComConversa = computed(
    () =>
      procurando.value &&
      !semAbas.value &&
      abas.value.find(aba => aba.count > 0 && aba.key !== abaAtiva.value)?.key
  );

  watch(
    [abaComConversa, () => state.nonce],
    ([aba, vez]) => {
      if (!aba || aberta === vez) return;
      aberta = vez;
      abrirAba(aba);
    },
    { immediate: true }
  );

  const comoChega = computed(() => {
    if (!procurando.value || !nenhumaConversa.value || !caixas.value.length)
      return '';
    return caixas.value.some(
      caixa => tipoDoIconeDaCaixa(caixa) === INBOX_TYPES.WHATSAPP
    )
      ? t('LISTA_DE_CONVERSAS.VAZIA.PRIMEIRA_NO_WHATSAPP')
      : t('LISTA_DE_CONVERSAS.VAZIA.PRIMEIRA');
  });

  return { nenhumaConversa, comoChega };
};
