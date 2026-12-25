<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import AgenteBotao from '../AgenteBotao.vue';

// #4229 — ninguém recebe a conversa quando o agente não sabe: o convite para escolher, no Pronto e na página do agente.
const props = defineProps({
  nome: { type: String, required: true },
  podeEscolher: { type: Boolean, default: false },
  // Os canais em que ninguém é avisado, quando nos outros a conversa já chega a alguém.
  semAviso: { type: Array, default: () => [] },
});

const emit = defineEmits(['escolher']);

const { t, locale } = useI18n();
const NS = 'AGENTS.JORNADA.PASSAGEM.CONVITE';

const parcial = computed(() => props.semAviso.length > 0);
const texto = computed(() => {
  if (!parcial.value) {
    return props.podeEscolher
      ? t(`${NS}.TEXTO`)
      : t(`${NS}.TEXTO_SEM_PERMISSAO`);
  }
  const canais = new Intl.ListFormat(locale.value.replace('_', '-'), {
    type: 'conjunction',
  }).format(props.semAviso);
  return props.podeEscolher
    ? t(`${NS}.TEXTO_PARCIAL`, { canais })
    : t(`${NS}.TEXTO_PARCIAL_SEM_PERMISSAO`, { canais });
});
</script>

<template>
  <section
    data-convite-quem-recebe
    aria-labelledby="convite-quem-recebe-titulo"
    class="flex flex-col gap-4 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6 sm:flex-row sm:items-center"
  >
    <div class="flex items-start flex-1 min-w-0 gap-3">
      <span
        class="grid rounded-lg place-items-center size-9 shrink-0 bg-n-amber-3"
        aria-hidden="true"
      >
        <span class="i-lucide-users size-5 text-n-amber-11" />
      </span>
      <div class="flex flex-col flex-1 min-w-0 gap-1">
        <h2
          id="convite-quem-recebe-titulo"
          class="m-0 text-base font-semibold text-n-slate-12"
        >
          {{
            podeEscolher || parcial
              ? t(`${NS}.TITULO`, { nome })
              : t(`${NS}.TITULO_SEM_PERMISSAO`, { nome })
          }}
        </h2>
        <p class="m-0 text-sm text-n-slate-11">
          {{ texto }}
        </p>
      </div>
    </div>
    <AgenteBotao
      v-if="podeEscolher"
      data-escolher-quem-recebe
      tamanho="lg"
      class="shrink-0 max-sm:w-full"
      @click="emit('escolher')"
    >
      {{ t(`${NS}.ACAO`) }}
    </AgenteBotao>
  </section>
</template>
