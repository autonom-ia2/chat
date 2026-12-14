import { computed, onBeforeUnmount, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import { useMapGetter } from 'dashboard/composables/store';
import instagramClient from 'dashboard/api/channel/instagramClient';

// #3492: "Conectar o Instagram" em Cuidar dos comentários. A ação depende da caixa e de quem toca (`acao`):
// - 'instagram': reconecta a MESMA caixa pelo login do Instagram (purpose cuidado_anuncio / cuidado_post) e volta para
//   esta tela, dando certo (`conexao=ok`) ou não (`conexao=nao_deu`). Pede integration_manage para gerar o link e
//   inbox_manage na volta (Instagram::Testers::OauthBinding). Vale também para a caixa do login único dos Anúncios
//   (#2406): o login do Facebook não tem a permissão de comentários, e entrar pelo Instagram é a volta documentada dela.
// - 'nova': a tela não conhece caixa do Instagram: conectar é criar a caixa (inbox_manage).
// - 'pedir': quem toca não tem a permissão do caminho: a tela diz a quem pedir, sem botão.
// `passo` traz o texto do que fazer e o rótulo do botão; `erro`, o que fazer quando o link do login não veio.
//
// target: () => { kind: 'ad' | 'post', id }; inboxId: computed com a caixa do Instagram do cuidado.
const KEY = 'META_ADS_COMMENTS_AI';

export const useReconectar = ({ target, inboxId }) => {
  const { t } = useI18n();
  const router = useRouter();
  const { accountScopedRoute } = useAccount();
  const podeCriarCaixa = usePermissionGranted('inbox_manage');
  const podeReautorizar = usePermissionGranted('integration_manage');
  const indo = ref(false);
  // Quando o link do login não veio: 'retry' passa tentando de novo (Meta fora, rede, erro 5xx); 'suporte', não
  // (recusa do servidor, que só a nossa equipe resolve: quem vê o botão já tem a permissão).
  const falha = ref(null);

  // A caixa na store de caixas: o @ (provider_name). Sem ela, o texto sem o @.
  const caixaPorId = useMapGetter('inboxes/getInbox');
  const caixa = computed(() =>
    inboxId.value ? caixaPorId.value(Number(inboxId.value)) || {} : {}
  );
  const perfil = computed(() => caixa.value.provider_name || '');

  const acao = computed(() => {
    if (!inboxId.value) return podeCriarCaixa.value ? 'nova' : 'pedir';
    return podeCriarCaixa.value && podeReautorizar.value
      ? 'instagram'
      : 'pedir';
  });

  const noAnuncio = () => target().kind === 'ad';
  const botao = computed(() => t(`${KEY}.SCREEN.CONNECT`));
  // O que fazer, sem o fim: o aviso do comentário soma "Aí toque em “Chamar no privado”".
  const passo = computed(() => {
    const CONNECT = `${KEY}.ON.SEND_PRIVATE.CONNECT`;
    if (acao.value === 'instagram') {
      const entre = perfil.value
        ? t(`${CONNECT}.ENTRE_COM`, {
            botao: botao.value,
            perfil: perfil.value,
          })
        : t(`${CONNECT}.ENTRE_SEM_PERFIL`, { botao: botao.value });
      return `${entre} ${t(`${CONNECT}.VOLTA_SOZINHA`)}`;
    }
    if (acao.value === 'nova') return t(`${CONNECT}.VOLTA_AQUI`);
    return t(`${KEY}.SCREEN.ASK_RECONNECT_${noAnuncio() ? 'AD' : 'POST'}`, {
      botao: botao.value,
    });
  });
  const erro = computed(() => {
    if (!falha.value) return '';
    return falha.value === 'retry'
      ? t(`${KEY}.SCREEN.RECONNECT_ERROR_RETRY`, { botao: botao.value })
      : t(`${KEY}.SCREEN.RECONNECT_ERROR_SUPORTE`, { botao: botao.value });
  });

  // Voltar do login pelo "voltar" do navegador pode trazer a página do cache, com o botão ainda girando.
  const soltar = () => {
    indo.value = false;
  };
  onMounted(() => window.addEventListener('pageshow', soltar));
  // Saiu da tela antes de o link chegar: o login não abre por cima da tela nova.
  let saiu = false;
  onBeforeUnmount(() => {
    saiu = true;
    window.removeEventListener('pageshow', soltar);
  });

  const conectar = async () => {
    // O botão girando ainda recebe o toque: um login só por vez.
    if (indo.value) return;
    falha.value = null;
    if (acao.value === 'nova') {
      router.push(accountScopedRoute('settings_inbox_new'));
      return;
    }
    if (acao.value !== 'instagram') return;
    const { id } = target();
    indo.value = true;
    try {
      const { data } = await instagramClient.generateAuthorization({
        inbox_id: Number(inboxId.value),
        return_to: 'meta_ads',
        purpose: noAnuncio() ? 'cuidado_anuncio' : 'cuidado_post',
        [noAnuncio() ? 'ad_id' : 'post_id']: String(id),
      });
      if (saiu) return;
      window.location.assign(data.url);
    } catch (error) {
      indo.value = false;
      const { status, data } = error?.response || {};
      falha.value =
        !status || status >= 500 || data?.error_code === 'meta_unavailable'
          ? 'retry'
          : 'suporte';
    }
  };

  return { acao, botao, passo, erro, indo, perfil, conectar };
};
