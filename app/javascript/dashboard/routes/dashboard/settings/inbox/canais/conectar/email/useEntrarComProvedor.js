// #3793 PR 5 — "Entrar com o Google / a Microsoft": pede ao servidor o endereço do login e leva a pessoa até lá. Enquanto
// a página do provedor abre, o botão fica girando e um segundo toque não faz nada (o duplo clique abria dois logins, e o
// primeiro voltava como "expirou"). Se a pessoa volta pelo "voltar" do navegador, a página vem da memória do navegador
// com o botão ainda girando: o `pageshow` solta o botão e avisa a tela, que mostra o que fazer.
import { onBeforeUnmount, onMounted, ref } from 'vue';
import googleClient from 'dashboard/api/channel/googleClient';
import microsoftClient from 'dashboard/api/channel/microsoftClient';
import { lembrarLogin } from './emailDaJornada';

export const useEntrarComProvedor = ({ aoVoltar } = {}) => {
  const entrando = ref(false);
  // 'sem_chave' (a conta ainda não tem a chave) | 'falhou' | ''
  const problema = ref('');

  const pedir = async (provedor, payload) => {
    const cliente = provedor === 'microsoft' ? microsoftClient : googleClient;
    const { data } = await cliente.generateAuthorization(payload);
    return data.url;
  };

  const entrar = async (provedor, email, extra = {}) => {
    if (entrando.value) return;
    entrando.value = true;
    problema.value = '';
    try {
      const url = await pedir(provedor, { email, ...extra });
      lembrarLogin({ provedor, email, ...extra });
      window.location.href = url;
    } catch (error) {
      entrando.value = false;
      const semChave =
        error?.response?.status === 422 &&
        error.response.data?.error === 'sem_chave_da_conta';
      problema.value = semChave ? 'sem_chave' : 'falhou';
    }
  };

  // O link da aprovação do administrador da Microsoft, para abrir aqui ou mandar a quem administra.
  const linkDaAprovacao = () => pedir('microsoft', { aprovacao: true });

  const voltou = evento => {
    if (!evento.persisted || !entrando.value) return;
    entrando.value = false;
    aoVoltar?.();
  };
  onMounted(() => window.addEventListener('pageshow', voltou));
  onBeforeUnmount(() => window.removeEventListener('pageshow', voltou));

  return { entrando, problema, entrar, linkDaAprovacao };
};
