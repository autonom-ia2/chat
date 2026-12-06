<script setup>
// #3326 — quem abre o painel no próprio celular da caixa não tem como ler o QR Code na tela dele. Só aparece em tela pequena.
// #3407: com o código de pareamento, o mesmo celular consegue: é só digitar o código no WhatsApp.
import { useI18n } from 'vue-i18n';

defineProps({
  caixa: { type: String, required: true },
  comCodigo: { type: Boolean, default: false },
});

const { t } = useI18n();
</script>

<template>
  <p
    class="max-w-md px-3 py-2 mb-0 text-sm text-start rounded-lg md:hidden bg-n-amber-3 text-n-slate-12"
  >
    {{
      comCodigo
        ? t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.MESMO_CELULAR_CODIGO')
        : t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.MESMO_CELULAR', { caixa })
    }}
  </p>
</template>
