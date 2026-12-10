<script setup>
// #3649 — a porta da escolha do canal: com adicionar_canal_novo ligada, a tela nova; desligada, a grade de sempre.
// Nada aparece antes de a conta chegar (F5): sem a conta não dá para saber a flag, e a grade antiga, montada por engano,
// apagaria o ?oauth_error do endereço antes de a tela nova mostrar o aviso. Se a conta não chega (o pedido falhou), a
// porta diz isso e busca de novo, sem tela em branco.
import { computed, onMounted, ref } from 'vue';
import { useRoute } from 'vue-router';
import { useStore } from 'vuex';
import { useMapGetter } from 'dashboard/composables/store';
import AdicionarCanalPage from './AdicionarCanalPage.vue';
import ChannelList from '../../ChannelList.vue';
import { useAdicionarCanalNovo } from './useAdicionarCanalNovo';

const route = useRoute();
const store = useStore();
const getAccount = useMapGetter('accounts/getAccount');
const contaCarregada = computed(
  () => !!getAccount.value(Number(route.params.accountId))?.features
);
const telaNova = useAdicionarCanalNovo();

// Começa "buscando" quando a conta falta: o aviso de falha não pisca antes da primeira busca.
const buscando = ref(!contaCarregada.value);
const buscarConta = async () => {
  buscando.value = true;
  await store.dispatch('accounts/get', { silent: true });
  buscando.value = false;
};
onMounted(() => {
  if (!contaCarregada.value) buscarConta();
});
</script>

<template>
  <template v-if="contaCarregada">
    <AdicionarCanalPage v-if="telaNova" />
    <ChannelList v-else />
  </template>
  <div
    v-else-if="!buscando"
    data-conta-nao-carregou
    class="flex flex-col items-start max-w-xl gap-3 p-5 mx-auto mt-10 rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak"
  >
    <p class="m-0 text-base text-n-slate-12" role="alert">
      {{ $t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.CONTA_NAO_CARREGOU.TEXTO') }}
    </p>
    <button
      type="button"
      data-buscar-conta
      class="inline-flex items-center gap-2 px-4 text-sm font-semibold transition min-h-11 rounded-xl text-n-blue-11 ring-1 ring-inset ring-n-blue-7 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
      @click="buscarConta"
    >
      <span class="i-lucide-refresh-cw size-4" aria-hidden="true" />
      {{ $t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.CONTA_NAO_CARREGOU.BOTAO') }}
    </button>
  </div>
</template>
