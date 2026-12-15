<script setup>
// #3910 — a porta do chat do site: com conectar_site_novo ligada, a jornada nova (Conectar › Quem atende › Pronto), que
// pede só o endereço e leva o código a quem cuida do site; desligada, o formulário de sempre. Como as outras portas,
// nada aparece antes de a conta chegar, e se ela não chega a tela diz isso e busca de novo.
import { computed, onMounted, ref } from 'vue';
import { useRoute } from 'vue-router';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import Website from '../../../channels/Website.vue';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import { FLAG_DO_SITE, useConectarWhatsappNovo } from '../jornada';
import ConectarSite from './ConectarSite.vue';

const route = useRoute();
const store = useStore();
const getAccount = useMapGetter('accounts/getAccount');
const contaCarregada = computed(
  () => !!getAccount.value(Number(route.params.accountId))?.features
);
const nova = useConectarWhatsappNovo(FLAG_DO_SITE);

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
    <ConectarSite v-if="nova" />
    <Website v-else />
  </template>
  <div v-else-if="!buscando" class="w-full max-w-xl p-5 mx-auto mt-10">
    <AvisoDaJornada
      data-conta-nao-carregou
      alerta
      :titulo="$t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.CONTA_NAO_CARREGOU.TEXTO')"
    >
      <template #acoes>
        <BotaoDaJornada
          data-buscar-conta
          icone="i-lucide-refresh-cw"
          :rotulo="
            $t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.CONTA_NAO_CARREGOU.BOTAO')
          "
          @click="buscarConta"
        />
      </template>
    </AvisoDaJornada>
  </div>
</template>
