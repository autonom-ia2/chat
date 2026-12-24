import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import CrmMetaAdsConnectionAPI from 'dashboard/api/crmMetaAdsConnection';
import instagramClient from 'dashboard/api/channel/instagramClient';
import { frontendURL } from 'dashboard/helper/URLHelper';

// "Ligar o Instagram" no fim da conexão dos Anúncios (#2406): liga o Instagram da Página escolhida com o login que já foi
// feito. Quando esse login não trouxe as permissões do Instagram (#4093), entrar de novo no Facebook não as traria: o toque
// segue direto para o login do Instagram. O endereço não veio? A pessoa toca de novo; falhou outra vez, abre a tela de
// conectar o Instagram, que tem os outros caminhos.
// page: computed com a Página escolhida (ou null). pelaPagina: computed; sem ele, o toque só abre a tela de conectar.
// estado: null, 'ligando', 'abrindo' ou 'nao_abriu'. erro: a chave do motivo que a pessoa resolve.
const ERROS = {
  not_own_token: 'NOT_OWN_TOKEN',
  no_instagram: 'NO_INSTAGRAM',
  page_not_granted: 'NOT_GRANTED',
  reconnect: 'RECONNECT',
  forbidden: 'FORBIDDEN',
  limit: 'LIMIT',
};

export const useLigarInstagram = ({ page, pelaPagina }) => {
  const route = useRoute();
  const router = useRouter();
  const estado = ref(null);
  const erro = ref(null);
  // O id da Página cujo Instagram este toque ligou: vale só para ela, como o erro.
  const ligadoDe = ref(null);
  const ligou = computed(
    () => Boolean(page.value) && ligadoDe.value === page.value.id
  );
  const ocupado = computed(() => ['ligando', 'abrindo'].includes(estado.value));

  // Voltar do Instagram pelo "voltar" do navegador pode trazer a página do cache, com o botão ainda girando.
  const soltar = () => {
    if (ocupado.value) estado.value = null;
  };
  let saiu = false;
  onMounted(() => window.addEventListener('pageshow', soltar));
  onBeforeUnmount(() => {
    saiu = true;
    window.removeEventListener('pageshow', soltar);
  });
  watch(page, () => {
    estado.value = null;
    erro.value = null;
  });

  const abrirTelaDeConectar = () =>
    router.push(
      frontendURL(
        `accounts/${route.params.accountId}/settings/inboxes/new/instagram`
      )
    );

  const abrirLogin = async () => {
    const segundaVez = estado.value === 'nao_abriu';
    estado.value = 'abrindo';
    try {
      const { data } = await instagramClient.generateAuthorization();
      if (!saiu) window.location.assign(data.url);
    } catch (falha) {
      if (saiu) return;
      if (segundaVez) {
        abrirTelaDeConectar();
        return;
      }
      estado.value = 'nao_abriu';
    }
  };

  const ligar = async () => {
    if (ocupado.value) return;
    erro.value = null;
    if (!pelaPagina.value) {
      abrirTelaDeConectar();
      return;
    }
    if (estado.value === 'nao_abriu') {
      await abrirLogin();
      return;
    }
    const { id } = page.value;
    estado.value = 'ligando';
    try {
      await CrmMetaAdsConnectionAPI.linkInstagram(id);
      ligadoDe.value = id;
      estado.value = null;
    } catch (falha) {
      estado.value = null;
      const { status, data } = falha?.response || {};
      if (data?.error === 'missing_permissions') {
        await abrirLogin();
        return;
      }
      erro.value = ERROS[status === 402 ? 'limit' : data?.error] || 'FAILED';
    }
  };

  return { estado, erro, ligou, ocupado, ligar };
};
