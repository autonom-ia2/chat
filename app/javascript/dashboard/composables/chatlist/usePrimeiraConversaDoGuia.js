// #4087: o Guia trouxe a pessoa até a lista atrás de uma conversa ("é aqui" em `conversations-list`). Lista vazia em
// "Resolvidas" volta às abertas; se a aba está vazia e outra tem conversa, abre a outra. Cada troca acontece uma vez só, e
// não muda o filtro que a pessoa guardou. Sem conversa nenhuma, a lista diz como fazer a primeira chegar.
import { computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import wootConstants from 'dashboard/constants/globals';
import { useGuideHighlight } from 'dashboard/store/modules/guideHighlight';
import { INBOX_TYPES, tipoDoIconeDaCaixa } from 'dashboard/helper/inbox';

// `semAbas`: a lista está filtrada (pasta, busca, link) e não mostra as abas. `contagemAtual`: os números das abas são do
// filtro que está na tela, não do anterior.
export const usePrimeiraConversaDoGuia = ({
  listaVazia,
  abas,
  contagemAtual,
  semAbas,
  abaAtiva,
  status,
  caixas,
  abrirAba,
  verAbertas,
}) => {
  const { t } = useI18n();
  const { state } = useGuideHighlight();
  let aberta = null;
  let vistas = null;

  const procurando = computed(
    () =>
      state.anchor === 'conversations-list' &&
      contagemAtual.value &&
      listaVazia.value
  );
  const nasAbertas = computed(
    () => status.value === wootConstants.STATUS_TYPE.OPEN
  );
  const nenhumaConversa = computed(
    () =>
      nasAbertas.value &&
      listaVazia.value &&
      !abas.value.some(aba => aba.count > 0)
  );
  const abaComConversa = computed(
    () =>
      procurando.value &&
      nasAbertas.value &&
      !semAbas.value &&
      abas.value.find(aba => aba.count > 0 && aba.key !== abaAtiva.value)?.key
  );

  watch(
    [() => procurando.value && !nasAbertas.value, () => state.nonce],
    ([outroStatus, vez]) => {
      if (!outroStatus || semAbas.value || vistas === vez) return;
      vistas = vez;
      verAbertas();
    },
    { immediate: true }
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
