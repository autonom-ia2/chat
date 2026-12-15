<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import { faleComAGente } from './faleComAGente';

// #3719 PR 3c — o botão "Fale com a gente": abre o WhatsApp de vendas da Hub2You (ou o e-mail da equipe) com a mensagem
// pronta, numa aba nova. A linha embaixo diz o que o toque abre. `motivo` escolhe a mensagem: a oferta, a suspensão ou a
// oferta da Prospecção (#3912 PR 2).
// A instalação sem o número e sem o e-mail abre a Central de Ajuda: o texto ao lado manda falar com a gente, e sem o
// botão seria um beco sem saída. Muita gente no computador não tem aplicativo de e-mail, e o toque não abre nada: o
// endereço fica escrito embaixo, com "Copiar".
const props = defineProps({
  motivo: {
    type: String,
    default: 'oferta',
    validator: v => ['oferta', 'suspensa', 'prospeccao'].includes(v),
  },
  // Sobre o topo escuro, o botão branco.
  noEscuro: { type: Boolean, default: false },
});

const { t } = useI18n();
const globalConfig = useMapGetter('globalConfig/get');
const { accountId, currentAccount } = useAccount();
const router = useRouter();
const F = 'INSURANCE.FALE';
const DICA = { whatsapp: 'WHATSAPP', email: 'EMAIL', central: 'CENTRAL' };

// Na suspensão, falar com a gente é o único passo: o botão principal. Na oferta, o principal é testar grátis.
const aparencia = computed(() => {
  if (props.noEscuro)
    return 'bg-white text-[#0D2344] hover:bg-white/90 focus-visible:outline-white';
  return props.motivo === 'suspensa'
    ? 'bg-n-blue-11 text-white dark:text-n-slate-1 hover:brightness-110 focus-visible:outline-n-blue-11'
    : 'bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 hover:bg-n-alpha-2 focus-visible:outline-n-blue-11';
});

const destino = computed(() => {
  const conta = currentAccount.value?.name || '';
  const M =
    { suspensa: 'SUSPENSA', prospeccao: 'PROSPECCAO' }[props.motivo] ||
    'OFERTA';
  return (
    faleComAGente(globalConfig.value, {
      mensagem: t(`${F}.MENSAGEM_${M}`, { conta }),
      assunto: t(`${F}.ASSUNTO_${M}`, { conta }),
    }) || {
      tipo: 'central',
      endereco: router.resolve({
        name: 'central_de_ajuda',
        params: { accountId: accountId.value },
      }).href,
    }
  );
});

const copia = ref('');
const copiar = async () => {
  try {
    await copyTextToClipboard(destino.value.email);
    copia.value = 'ok';
  } catch {
    copia.value = 'falhou';
  }
};
</script>

<template>
  <span class="flex flex-col items-start gap-2">
    <a
      data-fale-com-a-gente
      :data-canal="destino.tipo"
      :href="destino.endereco"
      target="_blank"
      rel="noopener noreferrer"
      class="inline-flex items-center justify-center gap-2 px-4 text-sm font-semibold no-underline transition rounded-xl min-h-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2"
      :class="aparencia"
    >
      <span class="i-lucide-message-circle size-4" aria-hidden="true" />
      {{ t(`${F}.BOTAO`) }}
      <span class="sr-only">{{ t(`${F}.NOVA_ABA`) }}</span>
    </a>
    <span
      class="text-sm"
      :class="noEscuro ? 'text-white/80' : 'text-n-slate-11'"
    >
      {{ t(`${F}.DICA_${DICA[destino.tipo]}`) }}
    </span>
    <span
      v-if="destino.email"
      class="flex flex-wrap items-center gap-x-3 gap-y-1 text-sm"
      :class="noEscuro ? 'text-white' : 'text-n-slate-12'"
    >
      <span data-endereco class="font-medium break-all select-all">
        {{ destino.email }}
      </span>
      <button
        type="button"
        data-copiar-endereco
        class="inline-flex items-center gap-1.5 px-2 font-semibold underline min-h-11 rounded-lg focus-visible:outline focus-visible:outline-2"
        @click="copiar"
      >
        <span
          class="size-4"
          :class="copia === 'ok' ? 'i-lucide-check' : 'i-lucide-copy'"
          aria-hidden="true"
        />
        {{ copia === 'ok' ? t(`${F}.COPIADO`) : t(`${F}.COPIAR`) }}
      </button>
      <span role="status" :class="copia === 'ok' ? 'sr-only' : ''">
        <template v-if="copia === 'ok'">{{ t(`${F}.COPIADO`) }}</template>
        <template v-else-if="copia === 'falhou'">
          {{ t(`${F}.NAO_COPIOU`) }}
        </template>
      </span>
    </span>
  </span>
</template>
