<script setup>
// #3793 PR 5 — a porta do e-mail: com conectar_email_novo ligada, a jornada nova (Conectar › Quem atende › Pronto), que
// descobre onde fica o e-mail e guia a chave do Google e da Microsoft; desligada, a escolha de sempre. Como as portas do
// WhatsApp, nada aparece antes de a conta chegar, e se ela não chega a tela diz isso e busca de novo.
import { computed, onMounted, ref } from 'vue';
import { useRoute } from 'vue-router';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import Email from '../../../channels/Email.vue';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import { FLAG_DO_EMAIL, useConectarWhatsappNovo } from '../jornada';
import ConectarEmail from './ConectarEmail.vue';

const route = useRoute();
const store = useStore();
const getAccount = useMapGetter('accounts/getAccount');
const contaCarregada = computed(
  () => !!getAccount.value(Number(route.params.accountId))?.features
);
const nova = useConectarWhatsappNovo(FLAG_DO_EMAIL);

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
    <ConectarEmail v-if="nova" />
    <Email v-else />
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
