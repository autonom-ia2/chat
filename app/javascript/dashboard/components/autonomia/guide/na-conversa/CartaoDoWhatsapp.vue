<script setup>
import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMediaQuery } from '@vueuse/core';
import { telefoneNoTexto } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import { conexaoCuidadosa } from './conexaoCuidadosa';
import WhatsappConectar from './WhatsappConectar.vue';

// #4253 — o WhatsApp que caiu, na conversa: com mais de um, a pessoa toca em qual.
// Reaberta a conversa, nada é pedido sozinho: se voltou, diz; se não, um botão.
const props = defineProps({
  // [{ id, name, waha_phone_number, via }]
  caixas: { type: Array, required: true },
  reaberta: { type: Boolean, default: false },
});
const emit = defineEmits(['mudou']);

const { t } = useI18n();
const texto = chave => t(`AUTONOMIA_GUIDE.NA_CONVERSA.WHATSAPP.${chave}`);
const noCelular = useMediaQuery('(max-width: 767px)');

const caixa = ref(props.caixas.length === 1 ? props.caixas[0] : null);
const api = computed(() => caixa.value && conexaoCuidadosa(caixa.value.via));
// olhando | fora | conectando | conectou
const passo = ref(props.reaberta && caixa.value ? 'olhando' : 'conectando');

const numeroDe = ({ waha_phone_number: numero }) =>
  numero
    ? telefoneNoTexto(numero)
        .replaceAll(' ', '\u00a0')
        .replaceAll('-', '\u2011')
    : '';

const escolher = escolhida => {
  caixa.value = escolhida;
  passo.value = 'conectando';
};

let saiu = false;
onBeforeUnmount(() => {
  saiu = true;
});
// O painel fechou no meio da leitura e abriu de novo: segue de onde estava.
const NO_MEIO = ['awaiting_scan', 'connecting'];
onMounted(async () => {
  if (passo.value !== 'olhando') return;
  let agora = 'fora';
  try {
    const { data } = await api.value.connection(caixa.value.id);
    if (data.connected) agora = 'conectou';
    else if (NO_MEIO.includes(data.status)) agora = 'conectando';
  } catch {
    // Sem resposta, o botão tenta de novo.
  }
  if (!saiu) passo.value = agora;
});
watch(passo, () => emit('mudou'), { flush: 'post' });
</script>

<template>
  <div
    v-if="passo !== 'olhando'"
    class="rounded-xl border border-n-weak bg-n-solid-1 p-4 shadow-sm"
    data-cartao-do-whatsapp
  >
    <div v-if="!caixa" class="flex flex-col gap-3">
      <button
        v-for="opcao in caixas"
        :key="opcao.id"
        type="button"
        class="flex min-h-14 w-full items-center gap-3 rounded-lg px-4 py-2 text-start text-base text-n-slate-12 outline outline-1 -outline-offset-1 outline-n-weak hover:bg-n-alpha-1 focus-visible:outline-2 focus-visible:outline-n-brand"
        @click="escolher(opcao)"
      >
        <span class="min-w-0 flex-1 break-words">
          {{ opcao.name }}
          <span class="block text-sm text-n-slate-11">
            {{ numeroDe(opcao) }}
          </span>
        </span>
        <Icon icon="i-lucide-chevron-right" class="size-5 shrink-0" />
      </button>
    </div>

    <div
      v-else-if="passo === 'conectou'"
      class="flex items-start gap-2"
      role="status"
    >
      <span
        class="grid size-6 shrink-0 place-items-center rounded-full bg-n-teal-9 text-white"
        aria-hidden="true"
      >
        <Icon icon="i-lucide-check" class="size-4" />
      </span>
      <div>
        <p class="mb-0 text-base font-semibold text-n-slate-12">
          {{ texto('CONECTADO') }}
        </p>
        <p class="mb-0 mt-2 text-base text-n-slate-11">
          {{ texto('CONECTADO_TEXTO') }}
        </p>
      </div>
    </div>

    <template v-else-if="passo === 'fora'">
      <p class="mb-0 text-base font-semibold text-n-slate-12">
        {{ texto('CONTINUA_FORA') }}
      </p>
      <p class="mb-0 mt-2 text-base text-n-slate-11">{{ numeroDe(caixa) }}</p>
      <Button
        lg
        class="mt-4 w-full"
        :label="texto(noCelular ? 'MOSTRAR_CODIGO' : 'MOSTRAR_QR')"
        @click="passo = 'conectando'"
      />
    </template>

    <WhatsappConectar
      v-else
      :inbox="caixa"
      :api="api"
      @conectou="passo = 'conectou'"
      @mudou="emit('mudou')"
    />
  </div>
</template>
