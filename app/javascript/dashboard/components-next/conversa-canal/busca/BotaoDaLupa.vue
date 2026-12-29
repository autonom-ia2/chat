<script setup>
// #3408 — a lupa no topo da conversa, como no WhatsApp Web: abre o painel "Buscar mensagens" (e fecha, se já aberto).
// Aparece para quem só lê também: buscar não muda nada na conversa.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import ButtonV4 from 'dashboard/components-next/button/Button.vue';
import { useBuscaNaConversa } from './useBuscaNaConversa';

const props = defineProps({
  conversaId: { type: Number, required: true },
});

const { t } = useI18n();
const { aberta, conversaId: daBusca, abrir, fechar } = useBuscaNaConversa();

const ligada = computed(
  () => aberta.value && daBusca.value === props.conversaId
);

const alternar = () => (ligada.value ? fechar() : abrir(props.conversaId));
</script>

<template>
  <ButtonV4
    v-tooltip="t('CONVERSA_CANAL.BUSCA.BOTAO')"
    data-lupa-da-conversa
    size="sm"
    variant="ghost"
    color="slate"
    icon="i-lucide-search"
    :aria-label="t('CONVERSA_CANAL.BUSCA.BOTAO')"
    :aria-pressed="ligada"
    class="relative rounded-md xl:shrink-0 after:absolute after:-inset-1.5 after:content-['']"
    :class="{ 'bg-n-alpha-2': ligada }"
    @click="alternar"
  />
</template>
