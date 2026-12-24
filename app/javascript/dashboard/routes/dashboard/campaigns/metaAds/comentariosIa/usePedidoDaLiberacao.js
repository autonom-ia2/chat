import { computed, onBeforeUnmount, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';

// #3492: o pedido à nossa equipe, com a mensagem pronta (conta, @ ou id da caixa, quem pede). Dois casos:
// - 'liberar': a leitura de comentários do Instagram ainda é liberada aos poucos pela Meta (a permissão está em teste: só
//   os Instagrams cadastrados como testadores do app têm). Entrar de novo não resolve; quem libera somos nós.
// - 'login': o botão "Entrar no Instagram" não abriu o login, e tentar de novo não resolve (recusa do servidor).
// O endereço é o do atendimento de cada instalação (WHATSAPP_CONNECTION_HELP_EMAIL, o mesmo do "Pedir ajuda" do WhatsApp,
// PedirAjudaPorEmail). Sem ele, ninguém recebe nada: a tela dá a frase pronta para copiar e mandar a quem atende a empresa; a Central de
// Ajuda não tem conversa com o atendimento, então nada de "Ver a ajuda".
// dados: () => ({ caso, perfil, caixaId, link }). `link`: o que a nossa equipe devolve depois de liberar. Sem o @ (quem não participa da caixa), o pedido leva o id da caixa.
const KEY = 'META_ADS_COMMENTS_AI.SCREEN.PEDIDO';

export const usePedidoDaLiberacao = dados => {
  const { t } = useI18n();
  const route = useRoute();
  const globalConfig = useMapGetter('globalConfig/get');
  const currentUser = useMapGetter('getCurrentUser');
  const getAccount = useMapGetter('accounts/getAccount');

  const endereco = computed(
    () => globalConfig.value?.whatsappConnectionHelpEmail?.trim() || ''
  );
  const caso = computed(() => (dados().caso === 'login' ? 'LOGIN' : 'LIBERAR'));
  const perfil = computed(() =>
    dados().perfil
      ? `@${dados().perfil}`
      : t(`${KEY}.EMAIL.CAIXA`, { id: dados().caixaId || '' })
  );
  const quem = computed(
    () => currentUser.value?.available_name || currentUser.value?.name || ''
  );
  const nomeDaConta = computed(
    () => getAccount.value?.(Number(route.params.accountId))?.name || ''
  );
  // O pedido inteiro numa frase: é o que se copia, com ou sem o e-mail do atendimento (#4093).
  const frase = computed(() =>
    t(`${KEY}.${caso.value}.FRASE`, {
      perfil: perfil.value,
      conta: nomeDaConta.value,
      id: route.params.accountId,
      quem: quem.value,
    })
  );
  const mailto = () => {
    const { accountId } = route.params;
    const linhas = [
      t(`${KEY}.${caso.value}.INTRO`),
      '',
      t(`${KEY}.EMAIL.CONTA`, { nome: nomeDaConta.value, id: accountId }),
      t(`${KEY}.EMAIL.PERFIL`, { perfil: perfil.value }),
      t(`${KEY}.EMAIL.QUEM`, { nome: quem.value }),
      ...(dados().link
        ? ['', t(`${KEY}.EMAIL.LINK`, { link: dados().link })]
        : []),
    ];
    const assunto = t(`${KEY}.${caso.value}.ASSUNTO`, {
      perfil: perfil.value,
      conta: accountId,
    });
    return `mailto:${endereco.value}?subject=${encodeURIComponent(assunto)}&body=${encodeURIComponent(linhas.join('\r\n'))}`;
  };

  const tocou = ref(false);
  const pedir = () => {
    // Em outra aba: quem usa o e-mail no navegador não perde esta tela.
    window.open(mailto(), '_blank', 'noopener');
    tocou.value = true;
  };

  const copiado = ref(false);
  // Já copiou alguma vez: sem o e-mail, a tela passa a dizer onde colar.
  const copiou = ref(false);
  let voltaDoCopiado = null;
  const copiar = async () => {
    try {
      await copyTextToClipboard(frase.value);
      copiado.value = true;
      copiou.value = true;
      clearTimeout(voltaDoCopiado);
      voltaDoCopiado = setTimeout(() => {
        copiado.value = false;
      }, 3000);
    } catch {
      useAlert(t(`${KEY}.NAO_COPIOU`));
    }
  };
  onBeforeUnmount(() => clearTimeout(voltaDoCopiado));

  // O passo: abrir o e-mail pronto ou, sem o endereço, copiar o pedido.
  const passo = computed(() => {
    if (endereco.value)
      return {
        texto: t(`${KEY}.${caso.value}.BOTAO`),
        icone: 'i-lucide-mail',
        fazer: pedir,
      };
    return copiado.value
      ? { texto: t(`${KEY}.COPIADO`), icone: 'i-lucide-check', fazer: copiar }
      : {
          texto: t(`${KEY}.COPIAR_FRASE`),
          icone: 'i-lucide-copy',
          fazer: copiar,
        };
  });

  return {
    caso,
    endereco,
    frase,
    tocou,
    copiado,
    copiou,
    pedir,
    copiar,
    passo,
  };
};
