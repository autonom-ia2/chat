// #3651 — o canal das telas da jornada (QR Code, Quem atende, Pronto), achado pelo número da rota. No F5 a lista de
// canais ainda não chegou: busca e diz que está buscando. Com a flag do canal desligada (a do celular ou a do oficial),
// estas telas não existem para a conta, e quem cai nelas por um endereço guardado vai para as configurações do canal.
import { computed, onMounted, ref, watchEffect } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import {
  FLAG_DO_CELULAR,
  FLAG_DO_EMAIL,
  FLAG_DO_OFICIAL,
  ehDoOficial,
  ehEmail,
  useConectarWhatsappNovo,
} from './jornada';

export const useCanalDaJornada = () => {
  const route = useRoute();
  const router = useRouter();
  const store = useStore();
  const accountId = computed(() => Number(route.params.accountId));
  const inboxId = computed(() => Number(route.params.inbox_id));
  // Quem escolheu "Agente de IA" no começo: o painel não lê isso do canal, então a escolha segue no endereço.
  const comIa = computed(() => route.query.ia === '1');

  const getInbox = useMapGetter('inboxes/getInbox');
  const caixa = computed(() => {
    const achada = getInbox.value(inboxId.value);
    return achada?.id ? achada : null;
  });
  const buscando = ref(!caixa.value);
  // A busca falhou (a internet, o servidor): não é "canal não achado", e a tela deixa tentar de novo.
  const falhou = ref(false);
  const buscarCanais = async () => {
    buscando.value = true;
    falhou.value = false;
    falhou.value = (await store.dispatch('inboxes/get')) === false;
    buscando.value = false;
  };
  onMounted(() => {
    if (!caixa.value) buscarCanais();
  });

  const getAccount = useMapGetter('accounts/getAccount');
  const doCelular = useConectarWhatsappNovo(FLAG_DO_CELULAR);
  const doOficial = useConectarWhatsappNovo(FLAG_DO_OFICIAL);
  const doEmail = useConectarWhatsappNovo(FLAG_DO_EMAIL);
  // A flag do tipo do canal. Enquanto o canal não chega, não decide: a outra flag tiraria a pessoa da tela à toa.
  const nova = computed(() => {
    if (ehEmail(caixa.value)) return doEmail.value;
    return ehDoOficial(caixa.value) ? doOficial.value : doCelular.value;
  });
  watchEffect(() => {
    const decide = caixa.value || !buscando.value;
    if (getAccount.value(accountId.value)?.features && decide && !nova.value) {
      router.replace({
        name: 'settings_inbox_show',
        params: { accountId: accountId.value, inboxId: inboxId.value },
      });
    }
  });

  const listaDeCanais = computed(() => ({
    name: 'settings_inbox_list',
    params: { accountId: accountId.value },
  }));

  // O WhatsApp oficial (Meta ou Twilio): a moldura e os textos mudam um pouco.
  const oficial = computed(() => ehDoOficial(caixa.value));
  // #3793 PR 5: o e-mail, com o logo e os textos dele.
  const email = computed(() => ehEmail(caixa.value));

  return {
    accountId,
    inboxId,
    comIa,
    caixa,
    oficial,
    email,
    buscando,
    falhou,
    buscarCanais,
    listaDeCanais,
  };
};
