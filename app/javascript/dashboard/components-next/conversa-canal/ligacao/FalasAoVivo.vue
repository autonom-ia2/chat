<script setup>
// #3530: o que a agente de IA e o cliente estão dizendo, enquanto as falas chegam a esta aba (voice_call.fala). Sem
// fala ainda (a aba abriu no meio da ligação ou ninguém falou), diz o que vai aparecer aqui.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useLigacoesWahaStore } from 'dashboard/stores/ligacoesWaha';
import { useConversaDaTela } from '../conversaDaTela';
import { nomeNaFala } from './ligacao';

const props = defineProps({
  callId: { type: String, default: '' },
  agente: { type: String, default: '' },
});

const { t } = useI18n();
const ligacoesWaha = useLigacoesWahaStore();
const falas = computed(() => ligacoesWaha.falas[props.callId] || []);
// O cliente pelo nome ("Carlos:"), como a agente; "Cliente:" só quando o nome não chega.
const conversa = useConversaDaTela();
const cliente = computed(() => {
  const nome = nomeNaFala(conversa.value?.meta?.sender?.name);
  return nome ? `${nome}:` : t('LIGACAO_NO_PAINEL.CONVERSA.CLIENTE');
});
</script>

<template>
  <div
    class="flex flex-col gap-2 mt-2 pt-2 ps-1 border-t border-[#0A0A0A]/10 dark:border-white/10"
    data-falas-ao-vivo
  >
    <p
      class="flex items-center gap-1.5 m-0 text-[13px] font-medium text-[#008069] dark:text-[#25D366]"
    >
      <span
        class="size-2 rounded-full bg-[#25D366] motion-safe:animate-pulse"
        aria-hidden="true"
      />
      {{ t('LIGACAO_NO_PAINEL.CONVERSA.AO_VIVO') }}
    </p>
    <p
      v-if="!falas.length"
      class="m-0 text-[13px] leading-[18px] text-[#0A0A0A]/70 dark:text-[#FAFAFA]/70"
      data-falas-esperando
    >
      {{ t('LIGACAO_NO_PAINEL.CONVERSA.AO_VIVO_ESPERANDO', { nome: agente }) }}
    </p>
    <ol
      role="log"
      aria-live="polite"
      class="flex flex-col gap-1.5 m-0 p-0 list-none"
    >
      <li
        v-for="(fala, indice) in falas"
        :key="indice"
        class="text-[14px] leading-[20px] text-[#0A0A0A] dark:text-[#FAFAFA]"
      >
        <span
          class="font-medium"
          :class="
            fala.lado === 'agente'
              ? 'text-[#008069] dark:text-[#25D366]'
              : 'text-[#0A0A0A] dark:text-[#FAFAFA]'
          "
        >
          {{ fala.lado === 'agente' ? `${nomeNaFala(agente)}:` : cliente }}
        </span>
        {{ fala.texto }}
      </li>
    </ol>
  </div>
</template>
