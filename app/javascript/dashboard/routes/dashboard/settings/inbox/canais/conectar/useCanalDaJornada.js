// #3651 — o canal das telas da jornada (QR Code, Quem atende, Pronto), achado pelo número da rota. No F5 a lista de
// canais ainda não chegou: busca e diz que está buscando. Com a flag desligada, estas telas não existem para a conta, e
// quem cai nelas por um endereço guardado vai para as configurações do canal.
import { computed, onMounted, ref, watchEffect } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useConectarWhatsappNovo } from './jornada';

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
  const nova = useConectarWhatsappNovo();
  watchEffect(() => {
    if (getAccount.value(accountId.value)?.features && !nova.value) {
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

  return {
    accountId,
    inboxId,
    comIa,
    caixa,
    buscando,
    falhou,
    buscarCanais,
    listaDeCanais,
  };
};
