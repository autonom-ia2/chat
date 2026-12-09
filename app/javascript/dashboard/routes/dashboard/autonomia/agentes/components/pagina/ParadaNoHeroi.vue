<script setup>
// #3530 — ao lado do interruptor do topo, quando a agente está parada pela chave da OpenAI da conta (sem crédito ou
// chave recusada). O interruptor fica travado (apertar não resolve e podia pausar a agente); aqui vai o caminho:
// quem administra a conta abre onde se resolve, e a equipe lê quem resolve, pelo nome.
import { useI18n } from 'vue-i18n';
import { useQuemAdministra } from 'dashboard/components-next/conversa-canal/ligacao/useQuemAdministra';
import { usePermissoesDaJornada } from '../../composables/usePermissoesDaJornada';
import { useCaminhosDasLigacoes } from '../../composables/useLigacoesDoAgente';

defineProps({
  // 'sem_credito' | 'chave_invalida'
  parada: { type: String, required: true },
});

const { t } = useI18n();
const { podeColocarChave } = usePermissoesDaJornada();
const { resolverAChave } = useCaminhosDasLigacoes();
const quemAdministra = useQuemAdministra();

// Chaves por extenso: a trava de i18n confere cada uma.
const CAMINHO = {
  sem_credito: 'AGENTS.JORNADA.PAGINA.PARADA.VER_COMO_POR_CREDITO',
  chave_invalida: 'AGENTS.JORNADA.PAGINA.PARADA.TROCAR_A_CHAVE',
};
</script>

<template>
  <button
    v-if="podeColocarChave"
    type="button"
    data-caminho-da-parada
    class="inline-flex items-center gap-1.5 px-2 text-sm font-semibold underline rounded-xl min-h-11 w-fit text-white hover:text-white/85 focus-visible:outline focus-visible:outline-2 focus-visible:outline-white"
    @click="resolverAChave(parada)"
  >
    {{ t(CAMINHO[parada]) }}
    <span
      v-if="parada === 'sem_credito'"
      class="i-lucide-external-link size-4 shrink-0"
      aria-hidden="true"
    />
  </button>
  <p v-else data-quem-resolve class="px-2 m-0 text-sm text-white/85">
    {{
      t('AGENTS.JORNADA.PAGINA.PARADA.QUEM_RESOLVE', { nome: quemAdministra })
    }}
  </p>
</template>
