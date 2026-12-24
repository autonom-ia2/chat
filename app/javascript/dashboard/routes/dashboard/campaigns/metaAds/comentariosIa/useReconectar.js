import { computed, onBeforeUnmount, onMounted, ref } from 'vue';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import { useMapGetter } from 'dashboard/composables/store';
import instagramClient from 'dashboard/api/channel/instagramClient';

// #3492: "Entrar no Instagram" em Cuidar dos comentários. A ação depende da caixa e de quem toca (`acao`):
// - 'instagram': reconecta a MESMA caixa pelo login do Instagram (purpose cuidado_anuncio / cuidado_post) e volta para
//   esta tela, dando certo (`conexao=ok`) ou não (`conexao=nao_deu`). Pede integration_manage para gerar o link e
//   inbox_manage na volta (Instagram::Testers::OauthBinding). Vale também para a caixa do login único dos Anúncios
//   (#2406): o login do Facebook não tem a permissão de comentários, e entrar pelo Instagram é a volta documentada dela.
// - 'nova': a tela não conhece caixa do Instagram: conectar é criar a caixa (inbox_manage).
// - 'pedir': quem toca não tem a permissão do caminho: a tela diz a quem pedir (AvisoDoInstagram).
// `falha`, quando o link do login não veio: 'retry_auto' (Meta fora, rede, 5xx: a tela já tentou de novo uma vez e
// tenta mais uma sozinha em 1 minuto), 'retry' (nem a do minuto deu: a pessoa toca de novo depois) ou 'suporte' (recusa
// do servidor, que só a nossa equipe resolve).
//
// target: () => { kind: 'ad' | 'post', id }; inboxId: computed com a caixa do Instagram do cuidado.
// Fora do cuidado (#4093, FaltaLiberarInstagram): `volta`, () => ({ purpose, ad_id | post_id | conversation_id }), diz a
// tela de onde a pessoa sai, da lista do servidor (Instagram::IntegrationHelper::REAUTH_PURPOSES); e `insiste: false`
// dispensa a tentativa de 1 minuto depois, que tiraria da tela quem já foi pedir ajuda.
const ESPERA_DA_SEGUNDA_TENTATIVA_MS = 3000;
const ESPERA_DA_TENTATIVA_SOZINHA_MS = 60000;

const voltaDoCuidado = ({ kind, id }) =>
  kind === 'ad'
    ? { purpose: 'cuidado_anuncio', ad_id: String(id) }
    : { purpose: 'cuidado_post', post_id: String(id) };

export const useReconectar = ({
  target,
  inboxId,
  volta = () => voltaDoCuidado(target()),
  insiste = true,
}) => {
  const router = useRouter();
  const { accountScopedRoute } = useAccount();
  const podeCriarCaixa = usePermissionGranted('inbox_manage');
  const podeReautorizar = usePermissionGranted('integration_manage');
  const indo = ref(false);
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

  // Voltar do login pelo "voltar" do navegador pode trazer a página do cache, com o botão ainda girando.
  const soltar = () => {
    indo.value = false;
  };
  onMounted(() => window.addEventListener('pageshow', soltar));
  // Saiu da tela antes de o link chegar: o login não abre por cima da tela nova.
  let saiu = false;
  let tentativaSozinha = null;
  // Cada ida ao login tem um número: a que a pessoa largou não abre depois.
  let ida = 0;
  onBeforeUnmount(() => {
    saiu = true;
    clearTimeout(tentativaSozinha);
    window.removeEventListener('pageshow', soltar);
  });

  const pedirLink = () =>
    instagramClient.generateAuthorization({
      inbox_id: Number(inboxId.value),
      return_to: 'meta_ads',
      ...volta(),
    });
  const passaSozinho = error => {
    const { status, data } = error?.response || {};
    return !status || status >= 500 || data?.error_code === 'meta_unavailable';
  };
  const esperar = ms =>
    new Promise(resolve => {
      setTimeout(resolve, ms);
    });

  const conectar = async ({ sozinha = false } = {}) => {
    // O botão girando ainda recebe o toque: um login só por vez.
    if (indo.value) return;
    clearTimeout(tentativaSozinha);
    falha.value = null;
    if (acao.value === 'nova') {
      router.push(accountScopedRoute('settings_inbox_new'));
      return;
    }
    if (acao.value !== 'instagram') return;
    indo.value = true;
    ida += 1;
    const minha = ida;
    const largou = () => saiu || minha !== ida;
    try {
      let resposta;
      try {
        resposta = await pedirLink();
      } catch (error) {
        // A Meta ou a rede falharam: o produto tenta de novo sozinho uma vez antes de pedir à pessoa.
        if (!passaSozinho(error)) throw error;
        await esperar(ESPERA_DA_SEGUNDA_TENTATIVA_MS);
        if (largou()) return;
        resposta = await pedirLink();
      }
      if (largou()) return;
      window.location.assign(resposta.data.url);
    } catch (error) {
      if (largou()) return;
      indo.value = false;
      if (!passaSozinho(error)) {
        falha.value = 'suporte';
        return;
      }
      // A Meta pode demorar a voltar: o produto espera 1 minuto e tenta de novo, sem a pessoa precisar tocar. Uma vez só.
      const tentaSozinha = insiste && !sozinha;
      falha.value = tentaSozinha ? 'retry_auto' : 'retry';
      if (tentaSozinha)
        tentativaSozinha = setTimeout(
          () => conectar({ sozinha: true }),
          ESPERA_DA_TENTATIVA_SOZINHA_MS
        );
    }
  };

  // A pessoa largou a entrada: nem o link que ainda vem, nem a tentativa sozinha a tiram desta tela.
  const desistir = () => {
    ida += 1;
    clearTimeout(tentativaSozinha);
    indo.value = false;
    if (falha.value === 'retry_auto') falha.value = 'retry';
  };

  return { acao, falha, indo, perfil, conectar: () => conectar(), desistir };
};
