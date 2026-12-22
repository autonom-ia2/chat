// #4012 — o link do Direct de um canal, com a mensagem de quem chega por ele, e o que a pessoa faz com os dois.
import { onBeforeUnmount, onMounted, ref } from 'vue';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import InboxesAPI from 'dashboard/api/inboxes';

export const MOSTRA_COPIADO = 3000;

export function useLinkDoDireto({ caixaId }) {
  const link = ref(null);
  const naoAbriu = ref(false);
  const abrindo = ref(false);
  const copiado = ref(false);
  // O navegador recusou a cópia: a tela mostra o endereço inteiro para a pessoa copiar.
  const naoCopiou = ref(false);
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
    InboxesAPI.copiouLinkDoInstagram(caixaId()).catch(() => {});
  };

  const copiar = async () => {
    clearTimeout(relogio);
    try {
      await copyTextToClipboard(link.value.url);
    } catch {
      naoCopiou.value = true;
      return;
    }
    naoCopiou.value = false;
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
    gravar(() => InboxesAPI.trocouLinkDoInstagram(caixaId()));

  onMounted(abrir);
  onBeforeUnmount(() => clearTimeout(relogio));

  return {
    link,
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
