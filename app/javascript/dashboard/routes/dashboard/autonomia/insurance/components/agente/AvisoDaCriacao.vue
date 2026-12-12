<script setup>
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useCanManage } from 'dashboard/composables/useCanManage';
import { useAgenteDaCotacao } from './useAgenteDaCotacao';
import { useCriarOAgente } from './useCriarOAgente';

// #3704 PR 2 (decisão 2) — o aviso no alto da aba depois da gaveta de criar:
// - criou (201): "pronto", e o próximo passo, escolher onde ele atende (quem não mexe nos agentes, a quem pedir);
// - já existia (409): a aba mostra o agente que existia, e o que foi escrito não foi usado.
// A gaveta fecha e o botão que a abriu some com o topo de "sem agente": o foco vem para cá, para o teclado e o leitor
// de tela saberem onde estão. Fica montado (v-show) para o estado da criação valer enquanto a aba está aberta.
const { t } = useI18n();
const NS = 'INSURANCE.AGENTE_CRIAR';
const { nome } = useAgenteDaCotacao();
const { jaExistia, acabouDeCriar } = useCriarOAgente();
const podeEscolherOCanal = useCanManage('autonomia_manage');

const mostra = computed(() => jaExistia.value || acabouDeCriar.value);

const aviso = ref(null);
watch(mostra, sim => {
  if (sim) nextTick(() => aviso.value?.focus());
});
</script>

<template>
  <div
    v-show="mostra"
    ref="aviso"
    :data-aviso-da-criacao="jaExistia ? 'existia' : 'criado'"
    :data-ja-existia="jaExistia || undefined"
    role="status"
    tabindex="-1"
    class="flex items-start gap-3 p-4 outline-none rounded-2xl ring-1 ring-inset focus-visible:ring-2"
    :class="
      jaExistia
        ? 'bg-n-blue-2 ring-n-blue-6 focus-visible:ring-n-blue-9'
        : 'bg-n-teal-2 ring-n-teal-6 focus-visible:ring-n-teal-9'
    "
  >
    <span
      aria-hidden="true"
      class="flex items-center justify-center text-white rounded-full shrink-0 size-7"
      :class="jaExistia ? 'bg-n-blue-9' : 'bg-n-teal-9'"
    >
      <span
        class="size-4"
        :class="jaExistia ? 'i-lucide-info' : 'i-lucide-check'"
      />
    </span>
    <div class="flex flex-col gap-1 min-w-0">
      <template v-if="jaExistia">
        <p class="m-0 text-base font-semibold text-n-slate-12">
          {{ t(`${NS}.JA_EXISTIA.TITULO`, { agente: nome }) }}
        </p>
        <p class="m-0 text-sm text-n-slate-12">
          {{ t(`${NS}.JA_EXISTIA.TEXTO`, { agente: nome }) }}
        </p>
      </template>
      <template v-else>
        <p class="m-0 text-base font-semibold text-n-slate-12">
          {{ t(`${NS}.CRIADO.TITULO`, { agente: nome }) }}
        </p>
        <p class="m-0 text-sm text-n-slate-12">
          {{
            podeEscolherOCanal
              ? t(`${NS}.CRIADO.TEXTO`, { agente: nome })
              : t(`${NS}.CRIADO.TEXTO_SEM_CANAL`, { agente: nome })
          }}
        </p>
      </template>
    </div>
  </div>
</template>
