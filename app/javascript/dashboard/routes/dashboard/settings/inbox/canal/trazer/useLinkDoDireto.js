// #4012 — o link do Direct de um canal, com a mensagem de quem chega por ele, e o que a pessoa faz com os dois.
import { computed, nextTick, onBeforeUnmount, onMounted, ref } from 'vue';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import InboxesAPI from 'dashboard/api/inboxes';

export const MOSTRA_COPIADO = 3000;

export function useLinkDoDireto({ caixaId }) {
  const link = ref(null);
  const arroba = computed(() => link.value?.endereco?.split('/').at(-1) || '');
  const naoAbriu = ref(false);
  const abrindo = ref(false);
  const copiado = ref(false);
  // Onde o navegador recusou a cópia, 'aviso' ou 'cartao': ali a tela mostra o endereço inteiro, já selecionado.
  const naoCopiou = ref('');
  let relogio = null;

  const abrir = async () => {
    abrindo.value = true;
    try {
      const { data } = await InboxesAPI.linkDoInstagram(caixaId());
      link.value = data;
      naoAbriu.value = !data.url;
    } catch {
      // O link que já estava na tela continua valendo.
      naoAbriu.value = !link.value?.url;
    }
    abrindo.value = false;
  };

  // O servidor guarda o @ que foi junto, para avisar se ele mudar. A pessoa não espera por isso.
  const levou = () => {
    InboxesAPI.copiouLinkDoInstagram(caixaId(), arroba.value).catch(() => {});
  };

  const copiar = async onde => {
    clearTimeout(relogio);
    try {
      await copyTextToClipboard(link.value.url);
    } catch {
      copiado.value = false;
      // Recusou de novo: o recado volta a ser lido e o endereço, selecionado.
      naoCopiou.value = '';
      await nextTick();
      naoCopiou.value = onde;
      return;
    }
    naoCopiou.value = '';
    copiado.value = true;
    relogio = setTimeout(() => {
      copiado.value = false;
    }, MOSTRA_COPIADO);
    levou();
  };

  // As duas devolvem se deu.
  const gravar = async chamada => {
    try {
      const { data } = await chamada();
      link.value = data;
      return true;
    } catch {
      return false;
    }
  };
  const salvarMensagem = mensagem =>
    gravar(() => InboxesAPI.salvarMensagemDoLink(caixaId(), mensagem));
  const trocou = () =>
    gravar(() => InboxesAPI.trocouLinkDoInstagram(caixaId(), arroba.value));

  onMounted(abrir);
  onBeforeUnmount(() => clearTimeout(relogio));

  return {
    link,
    arroba,
    naoAbriu,
    abrindo,
    copiado,
    naoCopiou,
    abrir,
    copiar,
    levou,
    salvarMensagem,
    trocou,
  };
}
