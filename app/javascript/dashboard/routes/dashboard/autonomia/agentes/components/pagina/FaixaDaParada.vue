<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useQuemAdministra } from 'dashboard/components-next/conversa-canal/ligacao/useQuemAdministra';
import AgenteBotao from '../AgenteBotao.vue';
import { usePermissoesDaJornada } from '../../composables/usePermissoesDaJornada';
import { useCaminhosDasLigacoes } from '../../composables/useLigacoesDoAgente';

// #3530 — a faixa da página quando a OpenAI recusou a chave da conta na última ligação (sem crédito ou chave que não
// vale mais). A agente está ligada, mas parada também nas mensagens, porque a chave é a mesma. Quem administra a conta
// tem o caminho (sem crédito, a cobrança da OpenAI; chave recusada, a página da chave); a equipe lê quem resolve, pelo
// nome de quem administra a conta.
const props = defineProps({
  // 'sem_credito' | 'chave_invalida'
  parada: { type: String, required: true },
  nome: { type: String, required: true },
});

const { t } = useI18n();
const { podeColocarChave } = usePermissoesDaJornada();
const { resolverAChave } = useCaminhosDasLigacoes();
const quemAdministra = useQuemAdministra();
// Chaves por extenso: a trava de i18n confere cada uma.
const FAIXA_DA_PARADA = {
  sem_credito: {
    titulo: 'AGENTS.JORNADA.PAGINA.PARADA.SEM_CREDITO_TITULO',
    textoAdmin: 'AGENTS.JORNADA.PAGINA.PARADA.SEM_CREDITO_TEXTO_ADMIN',
    textoEquipe: 'AGENTS.JORNADA.PAGINA.PARADA.SEM_CREDITO_TEXTO_EQUIPE',
    botao: 'AGENTS.JORNADA.PAGINA.PARADA.POR_CREDITO_NA_OPENAI',
    icone: 'i-lucide-wallet',
    iconeDireita: 'i-lucide-external-link',
  },
  chave_invalida: {
    titulo: 'AGENTS.JORNADA.PAGINA.PARADA.CHAVE_INVALIDA_TITULO',
    textoAdmin: 'AGENTS.JORNADA.PAGINA.PARADA.CHAVE_INVALIDA_TEXTO_ADMIN',
    textoEquipe: 'AGENTS.JORNADA.PAGINA.PARADA.CHAVE_INVALIDA_TEXTO_EQUIPE',
    botao: 'AGENTS.JORNADA.PAGINA.PARADA.TROCAR_A_CHAVE',
    icone: 'i-lucide-key-round',
  },
};
const faixa = computed(() => FAIXA_DA_PARADA[props.parada] || null);
</script>

<template>
  <!-- Raiz sempre presente (vue/no-root-v-if): o que some é o conteúdo. -->
  <div class="contents">
    <div
      v-if="faixa"
      data-faixa-parada
      :data-motivo="parada"
      role="status"
      class="flex flex-col gap-3 p-4 rounded-2xl bg-n-ruby-2 ring-1 ring-inset ring-n-ruby-6 sm:flex-row sm:items-center"
    >
      <div class="flex items-start flex-1 min-w-0 gap-3">
        <span
          class="size-5 mt-0.5 shrink-0 text-n-ruby-11"
          :class="faixa.icone"
          aria-hidden="true"
        />
        <div class="flex flex-col min-w-0 gap-1 text-sm">
          <p class="m-0 font-semibold text-n-slate-12">
            {{ t(faixa.titulo, { nome }) }}
          </p>
          <p class="m-0 text-n-slate-11">
            {{
              t(podeColocarChave ? faixa.textoAdmin : faixa.textoEquipe, {
                nome,
                admin: quemAdministra,
              })
            }}
          </p>
        </div>
      </div>
      <AgenteBotao
        v-if="podeColocarChave"
        data-resolver-parada
        class="shrink-0 max-sm:w-full"
        :icone="faixa.icone"
        :icone-direita="faixa.iconeDireita || ''"
        @click="resolverAChave(parada)"
      >
        {{ t(faixa.botao) }}
      </AgenteBotao>
    </div>
  </div>
</template>
