<script setup>
// #3530 — no topo da página, quando a agente está parada pela chave da OpenAI da conta (sem crédito ou chave
// recusada): no lugar do interruptor, um selo que não se aperta ("Parada: sem crédito"), porque ligar e desligar não
// resolve e podia pausar a agente. O caminho fica no aviso logo abaixo (FaixaDaParada), para quem administra; a equipe
// lê aqui quem resolve, pelo nome.
import { useI18n } from 'vue-i18n';
import { useQuemAdministra } from 'dashboard/components-next/conversa-canal/ligacao/useQuemAdministra';
import { usePermissoesDaJornada } from '../../composables/usePermissoesDaJornada';

defineProps({
  // 'sem_credito' | 'chave_invalida'
  parada: { type: String, required: true },
});

const { t } = useI18n();
const { podeColocarChave } = usePermissoesDaJornada();
const quemAdministra = useQuemAdministra();

// Chaves por extenso: a trava de i18n confere cada uma.
const SELO = {
  sem_credito: 'AGENTS.JORNADA.PAGINA.PARADA.LIGADA_SEM_CREDITO',
  chave_invalida: 'AGENTS.JORNADA.PAGINA.PARADA.LIGADA_CHAVE_INVALIDA',
};
</script>

<template>
  <div class="flex flex-col items-start gap-1">
    <!-- Um aviso, não um botão: contorno claro e texto branco em cima do fundo escuro do topo, ícone âmbar. -->
    <p
      role="status"
      data-selo-da-parada
      class="inline-flex items-center gap-2 px-3 py-1.5 m-0 text-sm font-semibold text-white rounded-full ring-1 ring-inset ring-white/40"
    >
      <span
        class="i-lucide-circle-pause size-4 shrink-0 text-n-amber-9"
        aria-hidden="true"
      />
      {{ t(SELO[parada]) }}
    </p>
    <p
      v-if="!podeColocarChave"
      data-quem-resolve
      class="px-1 m-0 text-sm text-white/85"
    >
      {{
        t('AGENTS.JORNADA.PAGINA.PARADA.QUEM_RESOLVE', { nome: quemAdministra })
      }}
    </p>
  </div>
</template>
