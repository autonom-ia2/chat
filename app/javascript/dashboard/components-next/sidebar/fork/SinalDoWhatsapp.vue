<script setup>
// #3326 — o sinal de WhatsApp desconectado no menu. A caixa fica dentro de "Conversas" e "Canais", que nascem fechados, então
// o sinal sobe para o que estiver fechado: em texto no menu aberto, como ponto no menu recolhido e no botão do celular.
import { useI18n } from 'vue-i18n';
import { useWhatsappCaido } from 'dashboard/components-next/conversa-canal/faixa-whatsapp/useWhatsappCaido';

defineProps({ ponto: { type: Boolean, default: false } });

const { t } = useI18n();
const { temCaixaFora, soSemData } = useWhatsappCaido();
</script>

<!-- eslint-disable-next-line vue/no-root-v-if -->
<template>
  <!-- O ponto é só visual: quem o usa põe o aviso no nome do botão. -->
  <!-- eslint-disable vue/no-bare-strings-in-template, @intlify/vue-i18n/no-raw-text -->
  <span
    v-if="temCaixaFora && ponto"
    aria-hidden="true"
    data-sinal="whatsapp-ponto"
    class="absolute grid text-xs font-bold leading-none rounded-full pointer-events-none place-content-center top-1 end-1 size-4 ring-2 bg-n-ruby-11 text-n-solid-1 ring-n-background"
    >!</span
  >
  <!-- eslint-enable vue/no-bare-strings-in-template, @intlify/vue-i18n/no-raw-text -->
  <span
    v-else-if="temCaixaFora"
    data-sinal="whatsapp"
    class="block text-xs font-medium leading-4 truncate text-n-ruby-11"
  >
    {{
      soSemData
        ? t('CONVERSA_CANAL.WHATSAPP_CAIU.NAO_CONECTADO')
        : t('CONVERSA_CANAL.WHATSAPP_CAIU.DESCONECTADO')
    }}
  </span>
</template>
