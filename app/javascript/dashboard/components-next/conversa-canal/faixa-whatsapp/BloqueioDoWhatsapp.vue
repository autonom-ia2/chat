<script setup>
// #3419 — o WhatsApp bloqueou o número da caixa. Ler QR Code não resolve: a tela diz até quando, que a caixa volta sozinha, como
// pedir a análise no celular e, para quem pode, como atender agora com outro número. Quem tira o bloqueio é só o WhatsApp.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import NextButton from 'dashboard/components-next/button/Button.vue';
import { useFusoDaConta } from 'dashboard/components-next/CampaignResult/quandoNaConta';
import { useAgora } from '../useAgora';
import { quandoVolta } from './quandoVolta';

const props = defineProps({
  // Fim do bloqueio, em segundos. Sem prazo: null.
  ate: { type: Number, default: null },
  // O motivo que o WhatsApp deu, quando deu.
  causa: { type: String, default: null },
  numero: { type: String, default: '' },
  // Quem gerencia já pediu o QR Code de outro número, e o login deste foi descartado: no fim do prazo, ele não volta sozinho.
  liberado: { type: Boolean, default: false },
  // Quem gerencia e quem recebeu a caixa por convite podem pôr outro número nela. O membro, não: a tela diz a quem pedir.
  podeTrocar: { type: Boolean, default: false },
  aQuem: { type: Array, default: () => [] },
  trocando: { type: Boolean, default: false },
  // #3651: na jornada de conectar o canal, a tela diz "canal" onde a aba Conexão diz "caixa", e o quadro de fora é dela.
  noCanal: { type: Boolean, default: false },
});

// `antigo`: o login deste número já foi descartado; quem gerencia lê o QR Code com ele de novo, quando o bloqueio acabar.
const emit = defineEmits(['trocar', 'antigo']);

const { t, locale } = useI18n();
const fuso = useFusoDaConta();
// Em segundos, de minuto em minuto.
const agora = useAgora();
const confirmando = ref(false);

// As frases que citam a caixa têm a versão do canal em CANAIS_DE_ATENDIMENTO.CONECTAR.BLOQUEIO, com as mesmas chaves.
const tb = (chave, valores) =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(
    props.noCanal
      ? `CANAIS_DE_ATENDIMENTO.CONECTAR.BLOQUEIO.${chave}`
      : `CONVERSA_CANAL.WHATSAPP_BLOQUEADO.${chave}`,
    valores
  );

const CAUSAS = {
  too_many_people: 'CONVERSA_CANAL.WHATSAPP_BLOQUEADO.CAUSA.MUITA_GENTE',
  blocked_by_users: 'CONVERSA_CANAL.WHATSAPP_BLOQUEADO.CAUSA.BLOQUEARAM',
  too_many_groups: 'CONVERSA_CANAL.WHATSAPP_BLOQUEADO.CAUSA.GRUPOS',
  same_message: 'CONVERSA_CANAL.WHATSAPP_BLOQUEADO.CAUSA.MESMA_MENSAGEM',
  broadcast_list: 'CONVERSA_CANAL.WHATSAPP_BLOQUEADO.CAUSA.LISTA',
};

const quando = computed(() =>
  quandoVolta(props.ate, {
    fuso: fuso.value,
    locale: locale?.value,
    t,
    agora: agora.value * 1000,
  })
);
// O prazo passou e o WhatsApp ainda não liberou: a tela não repete um horário que já foi.
const venceu = computed(() => Boolean(props.ate) && props.ate <= agora.value);
const titulo = computed(() => {
  if (!quando.value || venceu.value)
    return t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.TITULO');
  // Na jornada (#3651) o topo da tela já diz que o WhatsApp bloqueou: a caixa diz só até quando.
  return props.noCanal
    ? tb('ATE', { quando: quando.value })
    : t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.TITULO_ATE', {
        quando: quando.value,
      });
});
const motivo = computed(() =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  CAUSAS[props.causa] ? t(CAUSAS[props.causa]) : ''
);
const nomes = computed(() =>
  props.aQuem.length
    ? props.aQuem.join(t('CONVERSA_CANAL.WHATSAPP_CAIU.FAIXA.OU'))
    : tb('QUEM_GERENCIA')
);
// O número saiu da caixa (o login dele foi descartado): a tela diz o caminho de volta, e quem não pode conectar vê a quem pedir.
const saiu = () => {
  const numero =
    props.numero || t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.NUMERO_ANTIGO');
  if (!props.podeTrocar)
    return tb('SAIU_MEMBRO', {
      numero,
      nomes: nomes.value,
    });
  return props.ate
    ? tb('SAIU_COM_PRAZO', {
        numero,
        quando: quando.value,
      })
    : tb('SAIU_SEM_PRAZO', { numero });
};
// Enquanto o prazo dura, o celular bloqueado não lê QR Code: no fim dele, a tela volta sozinha ao QR Code de sempre.
const podeVoltarAoAntigo = computed(
  () => props.podeTrocar && props.liberado && !(props.ate && !venceu.value)
);
const depois = computed(() => {
  if (props.liberado) return saiu();
  if (venceu.value)
    return tb('VENCEU', {
      quando: quando.value,
    });
  return props.ate ? tb('SOZINHA_COM_PRAZO') : tb('SOZINHA_SEM_PRAZO');
});
// Quem gerencia costuma ter o celular; o membro, nem sempre.
const analise = computed(() =>
  props.podeTrocar
    ? t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.ANALISE', { numero: props.numero })
    : t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.ANALISE_MEMBRO', {
        numero: props.numero,
      })
);
const aQuemPedir = computed(() =>
  props.aQuem.length
    ? tb('PECA_PARA', { nomes: nomes.value })
    : tb('PECA_AO_ADMIN')
);
</script>

<template>
  <div
    data-conexao="bloqueada"
    class="flex flex-col gap-4"
    :class="
      noCanal
        ? 'items-stretch p-4 text-start rounded-2xl ring-1 ring-inset bg-n-ruby-2 ring-n-ruby-6 sm:p-5 [&_.text-sm]:text-base [&_.max-w-md]:max-w-none [&_button]:min-h-12 [&_button]:text-base'
        : 'items-center text-center px-4 py-8 border rounded-lg border-n-weak'
    "
  >
    <span class="size-8 text-n-ruby-11 i-lucide-shield-alert" />
    <div class="flex flex-col gap-1">
      <p
        role="alert"
        class="mb-0 text-n-slate-12"
        :class="noCanal ? 'text-lg font-semibold' : 'text-base font-medium'"
      >
        {{ titulo }}
      </p>
      <p v-if="motivo" class="max-w-md mb-0 text-sm text-n-slate-11">
        {{ t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.MOTIVO', { motivo }) }}
      </p>
    </div>

    <ul
      role="status"
      class="flex flex-col w-full max-w-md gap-3 p-4 mb-0 text-sm leading-6 list-none rounded-lg text-start text-n-slate-12"
      :class="noCanal ? 'bg-n-solid-1' : 'bg-n-alpha-1'"
    >
      <li class="flex gap-3">
        <span
          class="mt-1 shrink-0 i-lucide-message-circle-off size-4 text-n-ruby-11"
        />
        <span>{{ t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.ATE_LA') }}</span>
      </li>
      <li class="flex gap-3" data-bloqueio="depois">
        <span
          class="mt-1 shrink-0 size-4"
          :class="
            liberado
              ? 'i-lucide-info text-n-amber-11'
              : 'i-lucide-refresh-cw text-n-teal-11'
          "
        />
        <span>{{ depois }}</span>
      </li>
      <li v-if="numero" class="flex gap-3">
        <span
          class="mt-1 shrink-0 i-lucide-smartphone size-4 text-n-slate-11"
        />
        <span>{{ analise }}</span>
      </li>
    </ul>

    <div
      v-if="podeTrocar && confirmando"
      data-bloqueio="confirmar-outro"
      class="flex flex-col w-full max-w-md gap-3 p-4 border rounded-lg border-n-blue-7 bg-n-blue-2"
      :class="noCanal ? 'items-start' : 'items-center'"
    >
      <p class="mb-0 text-sm font-medium text-n-slate-12">
        {{ tb('CONFIRMAR_TITULO') }}
      </p>
      <p class="mb-0 text-sm text-n-slate-12 text-start">
        {{ tb('CONFIRMAR_AJUDA') }}
      </p>
      <p class="mb-0 text-sm font-medium text-n-slate-12 text-start">
        {{
          numero
            ? tb('CONFIRMAR_ANTIGO', {
                numero,
              })
            : tb('CONFIRMAR_ANTIGO_SEM_NUMERO')
        }}
      </p>
      <div
        class="flex flex-col w-full gap-2 sm:flex-row"
        :class="{ 'sm:justify-center': !noCanal }"
      >
        <NextButton
          class="min-h-11"
          icon="i-lucide-qr-code"
          :is-loading="trocando"
          :label="t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.CONFIRMAR')"
          @click="emit('trocar')"
        />
        <NextButton
          class="min-h-11"
          color="slate"
          variant="outline"
          :label="t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.CANCELAR')"
          @click="confirmando = false"
        />
      </div>
    </div>

    <div
      v-else
      class="flex flex-col w-full max-w-md gap-2"
      :class="noCanal ? 'items-start' : 'items-center'"
    >
      <!-- O login deste número foi descartado: a tela não promete a volta sozinha, e aqui está o caminho de volta a ele. -->
      <NextButton
        v-if="podeVoltarAoAntigo"
        class="mb-2 min-h-11"
        color="slate"
        variant="outline"
        icon="i-lucide-qr-code"
        :is-loading="trocando"
        :label="t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.CONECTAR_ANTIGO')"
        @click="emit('antigo')"
      />
      <p class="mb-0 text-sm font-medium text-n-slate-12">
        {{ t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.ATENDER_AGORA') }}
      </p>
      <!-- Sem prazo (ou com o prazo já vencido), outro número é o único jeito de continuar atendendo: o botão vem em destaque. -->
      <NextButton
        v-if="podeTrocar"
        class="min-h-11"
        :color="ate && !venceu && !noCanal ? 'slate' : 'blue'"
        :variant="ate && !venceu ? 'outline' : 'solid'"
        icon="i-lucide-smartphone"
        :label="t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.OUTRO_NUMERO')"
        @click="confirmando = true"
      />
      <p v-else class="mb-0 text-sm text-n-slate-12">{{ aQuemPedir }}</p>
    </div>

    <p class="max-w-md mb-0 text-sm text-n-slate-11">
      {{ t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.QUEM_RESOLVE') }}
    </p>
  </div>
</template>
