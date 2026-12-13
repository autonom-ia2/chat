<script setup>
import { useId } from 'vue';
import { useI18n } from 'vue-i18n';
import AgenteBotao from '../AgenteBotao.vue';

// #3845 — uma frase do resumo da gaveta de ligações: ícone, o que é ("Quando atende"), como está agora e, quando dá
// para mudar ali, o "Mudar" que abre só aquela escolha logo abaixo (o slot padrão). Aberta, o botão vira "Esconder"
// (não "Pronto", que pareceria salvo: quem salva é o rodapé); a frase acompanha cada mudança. O slot `nota` fica
// embaixo da frase (um link, um aviso curto).
defineProps({
  icone: { type: String, required: true },
  titulo: { type: String, required: true },
  texto: { type: String, required: true },
  aberta: { type: Boolean, default: false },
  // Sem o que abrir ali, a frase é só leitura.
  muda: { type: Boolean, default: true },
});

const emit = defineEmits(['alternar']);

const { t } = useI18n();
const NS = 'AGENTS.JORNADA.PAGINA.LIGACOES.GAVETA';
const id = `resumo-${useId()}`;
</script>

<template>
  <li class="flex flex-col gap-3 py-3 first:pt-0 last:pb-0">
    <div class="flex items-start gap-3">
      <span
        class="size-4 mt-0.5 shrink-0 text-n-teal-11"
        :class="icone"
        aria-hidden="true"
      />
      <div class="flex flex-col flex-1 min-w-0 gap-0.5">
        <!-- O "Mudar" fica só na linha do título: o texto embaixo usa a largura toda (no celular, menos quebras). -->
        <div class="flex items-center justify-between gap-3">
          <p
            :id="`${id}-titulo`"
            class="m-0 text-sm font-semibold text-n-slate-12"
          >
            {{ titulo }}
          </p>
          <AgenteBotao
            v-if="muda"
            data-mudar
            variante="fantasma"
            class="shrink-0 -my-2 -me-2"
            :icone="aberta ? 'i-lucide-chevron-up' : ''"
            :aria-expanded="aberta ? 'true' : 'false'"
            :aria-controls="`${id}-escolha`"
            :aria-label="
              aberta ? undefined : t(`${NS}.MUDAR_ARIA`, { parte: titulo })
            "
            @click="emit('alternar')"
          >
            {{ t(`${NS}.${aberta ? 'ESCONDER' : 'MUDAR'}`) }}
          </AgenteBotao>
        </div>
        <p data-texto class="m-0 text-sm break-words text-n-slate-11">
          {{ texto }}
        </p>
        <slot name="nota" />
      </div>
    </div>
    <div
      v-if="muda"
      v-show="aberta"
      :id="`${id}-escolha`"
      data-escolha
      role="group"
      :aria-labelledby="`${id}-titulo`"
      class="flex flex-col gap-4 p-4 rounded-xl bg-n-solid-1 ring-1 ring-inset ring-n-weak"
    >
      <slot />
    </div>
  </li>
</template>
