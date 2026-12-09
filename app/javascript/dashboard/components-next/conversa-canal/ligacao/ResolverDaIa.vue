<script setup>
// #3530: na ligação que a agente de IA não pôde atender, o caminho de quem administra a conta (a página da chave, com o
// guia e o Billing). A equipe só lê o motivo, na linha.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { usePermissoesDaJornada } from 'dashboard/routes/dashboard/autonomia/agentes/composables/usePermissoesDaJornada';
import { useCaminhosDasLigacoes } from 'dashboard/routes/dashboard/autonomia/agentes/composables/useLigacoesDoAgente';

const props = defineProps({
  motivo: { type: String, required: true },
});

const { t } = useI18n();
const { podeColocarChave } = usePermissoesDaJornada();
const { colocarChave } = useCaminhosDasLigacoes();

// Chaves por extenso: a trava de i18n confere cada uma.
const TEXTO = {
  sem_chave: 'LIGACAO_NO_PAINEL.CONVERSA.IA_COLOCAR_CHAVE',
  sem_credito: 'LIGACAO_NO_PAINEL.CONVERSA.IA_POR_CREDITO',
  chave_invalida: 'LIGACAO_NO_PAINEL.CONVERSA.IA_TROCAR_CHAVE',
};
const texto = computed(() =>
  TEXTO[props.motivo] && podeColocarChave.value ? t(TEXTO[props.motivo]) : ''
);
</script>

<template>
  <button
    v-if="texto"
    type="button"
    class="flex items-center gap-1.5 min-h-11 ps-[52px] text-start text-[13px] font-medium text-[#027EB5] dark:text-[#53BDEB] hover:underline focus-visible:underline"
    data-resolver-da-ia
    @click="colocarChave"
  >
    <span class="i-lucide-list-checks size-4 shrink-0" aria-hidden="true" />
    {{ texto }}
  </button>
</template>
