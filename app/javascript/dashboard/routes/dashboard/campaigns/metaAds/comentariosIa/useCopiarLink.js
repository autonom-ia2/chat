import { getCurrentScope, onScopeDispose, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';

// "Copiar o link" desta tela (ou do `endereco` dado, #4093), para mandar a quem pode resolver: o botão vira "Link copiado"
// por alguns segundos.
const VOLTA_MS = 4000;

export const useCopiarLink = (endereco = () => window.location.href) => {
  const { t } = useI18n();
  const copiado = ref(false);
  let volta = null;
  const copiar = async () => {
    try {
      await copyTextToClipboard(endereco());
      copiado.value = true;
      clearTimeout(volta);
      volta = setTimeout(() => {
        copiado.value = false;
      }, VOLTA_MS);
    } catch {
      useAlert(t('META_ADS_COMMENTS_AI.FILA.NAO_COPIOU'));
    }
  };
  if (getCurrentScope()) onScopeDispose(() => clearTimeout(volta));
  return { copiado, copiar };
};
