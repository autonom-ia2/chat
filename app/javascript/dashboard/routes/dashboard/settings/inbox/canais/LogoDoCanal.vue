<script setup>
// #3614 — o logo do canal: ladrilho na cor oficial da marca com o símbolo branco (Remix Icon). Igual no claro e no escuro.
// O WhatsApp do celular e o oficial usam o mesmo verde; a diferença fica no texto do cartão.
import { computed } from 'vue';
import { plataformaDoLogin, tipoDoCanal } from './estadoDoCanal';

const props = defineProps({
  caixa: { type: Object, required: true },
});

const WHATSAPP = { fundo: 'bg-[#25D366]', icone: 'i-ri-whatsapp-fill' };
const LADRILHOS = {
  WHATSAPP_CELULAR: WHATSAPP,
  WHATSAPP_OFICIAL: WHATSAPP,
  WHATSAPP,
  INSTAGRAM: {
    fundo:
      'bg-[linear-gradient(45deg,#FEDA75_0%,#FA7E1E_25%,#D62976_50%,#962FBF_75%,#4F5BD5_100%)]',
    icone: 'i-ri-instagram-fill',
  },
  MESSENGER: { fundo: 'bg-[#0866FF]', icone: 'i-ri-messenger-fill' },
  TELEGRAM: { fundo: 'bg-[#26A5E4]', icone: 'i-ri-telegram-2-fill' },
  TIKTOK: { fundo: 'bg-black', icone: 'i-ri-tiktok-fill' },
  X: { fundo: 'bg-black', icone: 'i-ri-twitter-x-fill' },
  LINE: { fundo: 'bg-[#06C755]', icone: 'i-ri-line-fill' },
  SMS: { fundo: 'bg-[#64748B]', icone: 'i-ri-message-3-fill' },
  LIGACOES: { fundo: 'bg-[#64748B]', icone: 'i-ri-phone-fill' },
  EMAIL: { fundo: 'bg-n-blue-9', icone: 'i-ri-mail-fill' },
  SITE: { fundo: 'bg-n-brand', icone: 'i-ri-chat-smile-3-fill' },
  API: { fundo: 'bg-[#64748B]', icone: 'i-ri-code-s-slash-line' },
  OUTRO: { fundo: 'bg-[#64748B]', icone: 'i-ri-chat-3-fill' },
};
const EMAIL_POR_PLATAFORMA = {
  GMAIL: { fundo: 'bg-[#EA4335]', icone: 'i-ri-google-fill' },
  OUTLOOK: { fundo: 'bg-[#0078D4]', icone: 'i-ri-mail-fill' },
};

const ladrilho = computed(() => {
  const tipo = tipoDoCanal(props.caixa);
  if (tipo === 'EMAIL')
    return (
      EMAIL_POR_PLATAFORMA[plataformaDoLogin(props.caixa)] || LADRILHOS.EMAIL
    );
  return LADRILHOS[tipo] || LADRILHOS.OUTRO;
});
</script>

<template>
  <span
    class="grid size-11 shrink-0 place-items-center rounded-xl text-white"
    :class="ladrilho.fundo"
    aria-hidden="true"
  >
    <span class="size-6" :class="ladrilho.icone" />
  </span>
</template>
