<script setup>
import { useI18n } from 'vue-i18n';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import { usePlanoDaCotacao } from './usePlanoDaCotacao';

// #3719 PR 3c — o corpo da aba com a Cotação suspensa: o que já existe continua à vista para ler, e o que grava (criar
// o agente, conectar, trocar a senha, salvar) some, junto das dicas que mandam tocar nesses botões
// (`data-dica-da-acao`). Botão apagado que não faz nada seria beco sem saída: o caminho de volta está no aviso do topo
// ("Fale com a gente"). O servidor recusa do mesmo jeito, e o `fieldset` desligado segura qualquer campo que sobre.
// Sem nada para ler (`vazia`: a aba sem o agente, ou sem a conexão), o corpo vira uma linha que diz o que vem depois.
// "Atualizar a página" fica fora da trava: quem já falou com a gente vê se voltou.
defineProps({
  // 'AMBOS' (sem agente e sem conexão), 'AGENTE' (falta criar o agente), 'CONEXAO' (falta conectar) ou null.
  vazia: {
    type: String,
    default: null,
    validator: v => v === null || ['AMBOS', 'AGENTE', 'CONEXAO'].includes(v),
  },
});

const { t } = useI18n();
const { bloqueada } = usePlanoDaCotacao();
const atualizar = () => window.location.reload();
</script>

<template>
  <div v-if="bloqueada" data-trava-da-suspensao class="flex flex-col gap-4">
    <div class="flex flex-wrap items-center justify-between gap-x-4 gap-y-3">
      <p
        class="flex items-center gap-2 m-0 text-base font-medium text-n-slate-11"
      >
        <span class="i-lucide-lock size-4 shrink-0" aria-hidden="true" />
        {{
          vazia
            ? t(`INSURANCE.PLANO.SUSPENSA.DEPOIS.${vazia}`)
            : t('INSURANCE.PLANO.SUSPENSA.TRAVA')
        }}
      </p>
      <AgenteBotao
        data-atualizar-pagina
        variante="fantasma"
        icone="i-lucide-rotate-cw"
        class="-ms-4 sm:ms-0"
        @click="atualizar"
      >
        {{ t('INSURANCE.PLANO.SUSPENSA.ATUALIZAR') }}
      </AgenteBotao>
    </div>
    <fieldset
      v-if="!vazia"
      disabled
      class="min-w-0 p-0 m-0 border-0 [&_[data-dica-da-acao]]:hidden [&_button]:hidden"
    >
      <slot />
    </fieldset>
  </div>
  <slot v-else />
</template>
