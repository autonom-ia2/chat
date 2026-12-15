// #3651 — o canal das telas da jornada (QR Code, Quem atende, Pronto), achado pelo número da rota. No F5 a lista de
// canais ainda não chegou: busca e diz que está buscando. Com a flag do canal desligada (a do celular ou a do oficial),
// estas telas não existem para a conta, e quem cai nelas por um endereço guardado vai para as configurações do canal.
import { computed, onMounted, ref, watchEffect } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import {
  FLAG_POR_CANAL,
  chaveDoCanal,
  ehDoOficial,
  ehEmail,
  ehSite,
  useFlagLigada,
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
  const ligada = useFlagLigada();
  // A chave do canal (#3910: o mapa `FLAG_POR_CANAL`) e a flag dela. Enquanto o canal não chega, não decide: a flag de
  // outro canal tiraria a pessoa da tela à toa.
  const chave = computed(() => chaveDoCanal(caixa.value));
  const nova = computed(() => ligada(FLAG_POR_CANAL[chave.value]));
  // Sem o canal (a busca falhou ou ele não existe), a tela mostra o "tentar de novo": nunca decide pela flag de outro canal.
  watchEffect(() => {
    if (
      getAccount.value(accountId.value)?.features &&
      caixa.value &&
      !nova.value
    ) {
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
  // #3910: o chat do site, com a parte 2 e os textos dele.
  const site = computed(() => ehSite(caixa.value));

  return {
    chave,
    accountId,
    inboxId,
    comIa,
    caixa,
    oficial,
    email,
    site,
    buscando,
    falhou,
    buscarCanais,
    listaDeCanais,
  };
};
