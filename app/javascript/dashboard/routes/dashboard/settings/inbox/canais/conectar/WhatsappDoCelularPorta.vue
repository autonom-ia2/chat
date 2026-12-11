<script setup>
// #3651 — a porta do formulário do WhatsApp do celular: com conectar_whatsapp_novo ligada, a jornada nova (Conectar ›
// Quem atende › Pronto); desligada, o formulário de sempre. Nada aparece antes de a conta chegar (F5): sem a conta não
// dá para saber a flag, e o formulário antigo piscaria antes do novo. Se a conta não chega (o pedido falhou), a porta
// diz isso e busca de novo, sem tela em branco (como a porta da escolha do canal, #3649).
import { computed, onMounted, ref } from 'vue';
import { useRoute } from 'vue-router';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import WhatsappApi from '../../channels/WhatsappApi.vue';
import ConectarNumero from './ConectarNumero.vue';
import AvisoDaJornada from './AvisoDaJornada.vue';
import BotaoDaJornada from './BotaoDaJornada.vue';
import { useConectarWhatsappNovo } from './jornada';

const route = useRoute();
const store = useStore();
const getAccount = useMapGetter('accounts/getAccount');
const contaCarregada = computed(
  () => !!getAccount.value(Number(route.params.accountId))?.features
);
const nova = useConectarWhatsappNovo();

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
    <ConectarNumero v-if="nova" />
    <WhatsappApi v-else />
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
