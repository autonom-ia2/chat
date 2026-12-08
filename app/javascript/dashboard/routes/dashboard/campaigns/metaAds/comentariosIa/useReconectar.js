import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import { useMapGetter } from 'dashboard/composables/store';
import instagramClient from 'dashboard/api/channel/instagramClient';

// #3492: "Conectar o Instagram" em Cuidar dos comentários reconecta a MESMA caixa do Instagram e volta para esta tela
// (purpose cuidado_anuncio / cuidado_post; o servidor decide os escopos e o caminho de volta). Antes, o botão abria a
// tela de nova caixa: a pessoa não tinha caminho de volta e, entrando com outro Instagram, criava uma segunda caixa.
// Reautorizar pede integration_manage para gerar o link e inbox_manage na volta (Instagram::Testers::OauthBinding).
// A caixa que veio do login único dos Anúncios (#2406, `instagram_login: 'facebook'`) não passa pelo login do Instagram,
// que trocaria o login dela sem a pessoa saber: volta a ser ligada por "Entrar com o Facebook", na Conexão de Anúncios.
// Sem a caixa do Instagram (o Facebook, ou a caixa que a tela não conhece), segue a tela de conectar de sempre.
//
// target: () => { kind: 'ad' | 'post', id }; inboxId: computed com a caixa do Instagram do cuidado.
export const useReconectar = ({ target, inboxId }) => {
  const { t } = useI18n();
  const router = useRouter();
  const { accountScopedRoute } = useAccount();
  const podeCriarCaixa = usePermissionGranted('inbox_manage');
  const podeReautorizar = usePermissionGranted('integration_manage');
  const indo = ref(false);
  // A caixa na store de caixas (o @ em provider_name e o login dela). Sem ela, o texto e o caminho de sempre.
  const caixaPorId = useMapGetter('inboxes/getInbox');
  const caixa = computed(() =>
    inboxId.value ? caixaPorId.value(Number(inboxId.value)) || {} : {}
  );
  const perfil = computed(() => caixa.value.provider_name || '');
  const peloFacebook = computed(
    () => caixa.value.instagram_login === 'facebook'
  );

  const naMesmaCaixa = rede =>
    rede === 'instagram' &&
    !peloFacebook.value &&
    Boolean(inboxId.value) &&
    podeCriarCaixa.value &&
    podeReautorizar.value;
  const podeReconectar = computed(() => naMesmaCaixa('instagram'));

  const conectar = async rede => {
    if (rede === 'instagram' && peloFacebook.value) {
      router.push(
        accountScopedRoute('campaigns_meta_ads_index', {}, { aba: 'conexao' })
      );
      return;
    }
    if (!naMesmaCaixa(rede)) {
      router.push(accountScopedRoute('settings_inbox_new'));
      return;
    }
    const { kind, id } = target();
    indo.value = true;
    try {
      const { data } = await instagramClient.generateAuthorization({
        inbox_id: Number(inboxId.value),
        return_to: 'meta_ads',
        purpose: kind === 'ad' ? 'cuidado_anuncio' : 'cuidado_post',
        [kind === 'ad' ? 'ad_id' : 'post_id']: String(id),
      });
      window.location.assign(data.url);
    } catch {
      indo.value = false;
      useAlert(t('META_ADS_COMMENTS_AI.SCREEN.RECONNECT_ERROR'));
    }
  };

  return { conectar, podeReconectar, indo, perfil, peloFacebook };
};
