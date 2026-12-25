<script setup>
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import AgenteGaveta from '../AgenteGaveta.vue';
import AgenteBotao from '../AgenteBotao.vue';
import AgenteErro from '../AgenteErro.vue';
import EscolhaRadio from '../EscolhaRadio.vue';

// #4229 — "Quem recebe a conversa?": uma escolha, com o mais comum já marcado, e Salvar. O que falta por dentro (o funil,
// a passagem, a pessoa no canal) o servidor completa. Falhou: a escolha continua marcada, com "Tentar de novo".
const props = defineProps({
  nome: { type: String, required: true },
  opcoes: { type: Array, required: true },
  inicial: { type: [String, Number], default: null },
  // Outros canais em que a escolha também passa a valer.
  tambem: { type: Array, default: () => [] },
  salvando: { type: Boolean, default: false },
  falhou: { type: Boolean, default: false },
});

const emit = defineEmits(['fechar', 'salvar']);

const { t, locale } = useI18n();
const NS = 'AGENTS.JORNADA.PASSAGEM.GAVETA';

const quem = ref(props.inicial);
const emLista = nomes =>
  new Intl.ListFormat(locale.value.replace('_', '-'), {
    type: 'conjunction',
  }).format(nomes);
</script>

<template>
  <AgenteGaveta :titulo="t(`${NS}.TITULO`)" @fechar="emit('fechar')">
    <p class="m-0 text-base text-n-slate-12">
      {{ t(`${NS}.TEXTO`, { nome }) }}
    </p>
    <EscolhaRadio v-model="quem" :rotulo="t(`${NS}.TITULO`)" :opcoes="opcoes" />
    <p v-if="tambem.length" data-tambem class="m-0 text-sm text-n-slate-11">
      {{ t(`${NS}.TAMBEM`, { canais: emLista(tambem) }) }}
    </p>
    <template #rodape>
      <AgenteErro
        v-if="falhou"
        data-erro
        :titulo="t(`${NS}.ERRO`)"
        :garantia="t(`${NS}.ERRO_GARANTIA`)"
        :acao="t('AGENTS.JORNADA.COMUM.TENTAR_DE_NOVO')"
        :carregando="salvando"
        bloco
        @acao="emit('salvar', quem)"
      />
      <AgenteBotao
        v-else
        data-salvar
        tamanho="xl"
        bloco
        :carregando="salvando"
        :rotulo-carregando="t(`${NS}.SALVANDO`)"
        @click="emit('salvar', quem)"
      >
        {{ t(`${NS}.SALVAR`) }}
      </AgenteBotao>
    </template>
  </AgenteGaveta>
</template>
