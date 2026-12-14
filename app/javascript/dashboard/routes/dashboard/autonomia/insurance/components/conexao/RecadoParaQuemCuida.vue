<script setup>
import { computed, onBeforeUnmount, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'dashboard/composables/store';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';

// #3703 PR 5 — quem só vê (sem `insurance_manage`, o servidor recusa as ações) não fica olhando um problema sem saída:
// a tela diz quem resolve, pelo nome, e dá o recado pronto para copiar (decisão 6). Quem resolve são os
// administradores da conta (a lista da equipe, que todo agente pode ler).
const props = defineProps({
  // O recado, já com o que aconteceu e o que pedir.
  recado: { type: String, required: true },
});

const { t } = useI18n();
const store = useStore();
const NS = 'INSURANCE.CONEXAO_NOVA.FALHA.QUEM';
// Até três nomes; mais que isso, "ou outra pessoa que administra a conta".
const MAXIMO = 3;

// Quem está olhando a tela nunca aparece como quem resolve: mandaria o recado para si mesmo.
const administradores = computed(() =>
  (store.getters['agents/getAgents'] || [])
    .filter(
      pessoa =>
        pessoa.role === 'administrator' &&
        pessoa.id !== store.getters.getCurrentUser?.id
    )
    .map(pessoa => pessoa.available_name || pessoa.name)
    .filter(Boolean)
);

onMounted(() => {
  if (!store.getters['agents/getAgents']?.length) store.dispatch('agents/get');
});

const quem = computed(() => {
  const nomes = administradores.value;
  if (!nomes.length) return t(`${NS}.NINGUEM`);
  const mostrados = nomes.slice(0, MAXIMO);
  let lista = mostrados[0];
  if (nomes.length > MAXIMO) {
    lista = t(`${NS}.OUTRA`, { nomes: mostrados.join(', ') });
  } else if (mostrados.length > 1) {
    lista = t(`${NS}.OU`, {
      primeiros: mostrados.slice(0, -1).join(', '),
      ultimo: mostrados[mostrados.length - 1],
    });
  }
  return t(`${NS}.TEXTO`, { nomes: lista });
});

// '' | 'COPIADO' | 'NAO_COPIOU' (navegador que bloqueia a cópia: o recado está escrito logo acima).
const resultado = ref('');
let saiu = false;
onBeforeUnmount(() => {
  saiu = true;
});
const copiar = async () => {
  let copiou = true;
  try {
    await copyTextToClipboard(props.recado);
  } catch {
    copiou = false;
  }
  if (saiu) return;
  resultado.value = copiou ? 'COPIADO' : 'NAO_COPIOU';
};

const aviso = computed(() => {
  if (resultado.value === 'NAO_COPIOU') return t(`${NS}.NAO_COPIOU`);
  const primeiro = administradores.value[0];
  return primeiro
    ? t(`${NS}.COPIADO`, { nome: primeiro })
    : t(`${NS}.COPIADO_SEM_NOME`);
});
</script>

<template>
  <div data-recado-para-quem-cuida class="flex flex-col items-start gap-3">
    <p data-quem-cuida class="m-0 text-sm text-n-slate-12">
      {{ quem }} {{ t(`${NS}.MANDE`) }}
    </p>
    <p
      data-recado
      class="w-full max-w-xl px-4 py-3 m-0 text-sm italic select-text rounded-xl bg-n-alpha-1 text-n-slate-12 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
    >
      {{ recado }}
    </p>
    <div class="flex flex-wrap items-center gap-3">
      <AgenteBotao
        data-copiar-recado
        tamanho="lg"
        :icone="resultado === 'COPIADO' ? 'i-lucide-check' : 'i-lucide-copy'"
        @click="copiar"
      >
        {{ t(`${NS}.COPIAR`) }}
      </AgenteBotao>
      <!-- Sempre na tela, vazio até a cópia: o leitor de tela lê quando o texto muda. -->
      <p
        data-recado-copiado
        role="status"
        class="m-0 text-sm"
        :class="resultado === 'COPIADO' ? 'text-n-teal-11' : 'text-n-slate-12'"
      >
        {{ resultado ? aviso : '' }}
      </p>
    </div>
  </div>
</template>
