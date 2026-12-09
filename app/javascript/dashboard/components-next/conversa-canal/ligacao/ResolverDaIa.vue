<script setup>
// #3530: na ligação que a agente de IA não pôde atender, o caminho de quem administra a conta, o mesmo da gravação
// (#3508): sem crédito, a cobrança da OpenAI; sem chave ou chave recusada, a página da chave. A equipe só lê o motivo.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { usePermissoesDaJornada } from 'dashboard/routes/dashboard/autonomia/agentes/composables/usePermissoesDaJornada';
import { useCaminhosDasLigacoes } from 'dashboard/routes/dashboard/autonomia/agentes/composables/useLigacoesDoAgente';

const props = defineProps({
  motivo: { type: String, required: true },
});

const { t } = useI18n();
const { podeColocarChave } = usePermissoesDaJornada();
const { resolverAChave } = useCaminhosDasLigacoes();

// Chaves por extenso: a trava de i18n confere cada uma.
const TEXTO = {
  sem_chave: 'LIGACAO_NO_PAINEL.CONVERSA.IA_COLOCAR_CHAVE',
  sem_credito: 'LIGACAO_NO_PAINEL.CONVERSA.IA_POR_CREDITO',
  chave_invalida: 'LIGACAO_NO_PAINEL.CONVERSA.IA_TROCAR_CHAVE',
};
const ICONE = {
  sem_chave: 'i-lucide-key-round',
  sem_credito: 'i-lucide-wallet',
  chave_invalida: 'i-lucide-key-round',
};
const texto = computed(() =>
  TEXTO[props.motivo] && podeColocarChave.value ? t(TEXTO[props.motivo]) : ''
);
// Quem não pode resolver lê a quem pedir, em vez de ficar sem caminho.
const paraAEquipe = computed(
  () => Boolean(TEXTO[props.motivo]) && !podeColocarChave.value
);
</script>

<template>
  <button
    v-if="texto"
    type="button"
    class="flex flex-wrap items-center gap-x-1.5 min-h-11 ps-[52px] text-start leading-[18px] text-[13px] font-medium text-[#027EB5] dark:text-[#53BDEB] hover:underline focus-visible:underline"
    data-resolver-da-ia
    @click="resolverAChave(motivo)"
  >
    <span :class="ICONE[motivo]" class="size-4 shrink-0" aria-hidden="true" />
    {{ texto }}
    <span
      v-if="motivo === 'sem_credito'"
      class="i-lucide-external-link size-3.5 shrink-0"
      aria-hidden="true"
    />
  </button>
  <p
    v-else-if="paraAEquipe"
    class="m-0 ps-[52px] py-1 text-[13px] leading-[18px] text-[#0A0A0A]/70 dark:text-[#FAFAFA]/70"
    data-avise-o-admin
  >
    {{ t('LIGACAO_NO_PAINEL.CONVERSA.IA_AVISE_ADMIN') }}
  </p>
</template>
