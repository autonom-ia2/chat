<script setup>
import { computed, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';

// #3704 PR 2 — o pedido de ajuda quando a instalação não tem o e-mail da equipe (a reserva: em produção o e-mail
// existe). A Central de Ajuda abre numa aba nova e, junto, fica à vista o recado pronto para levar ao chat de suporte
// dela: o que aconteceu, a conta e quem tentou. Assim a pessoa sempre tem o que mandar a alguém, e a gaveta continua
// aberta com o que ela escreveu. `motivo`: REDE ou NOSSO (GAVETA.PEDIDO.MOTIVO).
const props = defineProps({
  motivo: { type: String, required: true },
  principal: { type: Boolean, default: false },
});

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const NS = 'INSURANCE.AGENTE_CRIAR.GAVETA';
const currentUser = useMapGetter('getCurrentUser');
const getAccount = useMapGetter('accounts/getAccount');

const recado = computed(() => {
  const conta = route.params.accountId;
  return [
    t(`${NS}.PEDIDO.INTRO`),
    t('CANAIS_DE_ATENDIMENTO.CONECTAR.AJUDA.O_QUE', {
      // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      motivo: t(`${NS}.PEDIDO.MOTIVO.${props.motivo}`),
    }),
    t('CANAIS_DE_ATENDIMENTO.CONECTAR.AJUDA.CONTA', {
      nome: getAccount.value(Number(conta))?.name || '',
      conta,
    }),
    t('CANAIS_DE_ATENDIMENTO.CONECTAR.AJUDA.QUEM', {
      quem: currentUser.value?.available_name || currentUser.value?.name || '',
    }),
  ].join('\n');
});

const abrirCentral = () => {
  const { href } = router.resolve({
    name: 'central_de_ajuda',
    params: { accountId: route.params.accountId },
  });
  window.open(href, '_blank', 'noopener');
};

// "Copiado" só depois de a cópia dar certo; se falhar, o recado fica selecionado no campo para copiar à mão (no
// celular, tocar e segurar).
const campo = ref(null);
const copiou = ref(null);
const copiar = async () => {
  try {
    await copyTextToClipboard(recado.value);
    copiou.value = 'sim';
  } catch (e) {
    copiou.value = 'nao';
    await nextTick();
    campo.value?.focus({ preventScroll: true });
    campo.value?.select();
  }
};
</script>

<template>
  <div data-recado-suporte class="flex flex-col gap-2">
    <p class="m-0 text-sm font-medium text-n-slate-12">
      {{ t(`${NS}.RECADO.TITULO`) }}
    </p>
    <textarea
      ref="campo"
      data-recado-suporte-campo
      readonly
      rows="6"
      :aria-label="t(`${NS}.RECADO.TITULO`)"
      :value="recado"
      class="w-full px-3 py-2 m-0 text-sm border-0 outline-none resize-none min-h-32 rounded-xl bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-weak focus-visible:ring-2 focus-visible:ring-n-blue-9"
    />
    <div class="flex flex-wrap items-center gap-3">
      <AgenteBotao
        data-copiar-recado-suporte
        :variante="principal ? 'primario' : 'contorno'"
        tamanho="lg"
        @click="copiar"
      >
        <span class="i-lucide-copy size-4" aria-hidden="true" />
        {{ t(`${NS}.RECADO.COPIAR`) }}
      </AgenteBotao>
      <AgenteBotao
        data-abrir-central
        variante="contorno"
        tamanho="lg"
        @click="abrirCentral"
      >
        <span class="i-lucide-external-link size-4" aria-hidden="true" />
        {{ t(`${NS}.RECADO.ABRIR`) }}
      </AgenteBotao>
    </div>
    <p
      role="status"
      data-recado-suporte-copiado
      class="m-0 text-sm font-medium"
      :class="copiou === 'sim' ? 'text-n-teal-11' : 'text-n-slate-12'"
    >
      <template v-if="copiou === 'sim'">
        {{ t(`${NS}.RECADO.COPIADO`) }}
      </template>
      <template v-else-if="copiou === 'nao'">
        {{ t(`${NS}.RECADO.NAO_COPIOU`) }}
      </template>
    </p>
  </div>
</template>
