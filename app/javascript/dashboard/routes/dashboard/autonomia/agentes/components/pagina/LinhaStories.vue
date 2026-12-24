<script setup>
import { useId } from 'vue';
import { useI18n } from 'vue-i18n';

// #4011 — a linha "Stories do Instagram" no resumo da página do agente: o que ele faz quando a pessoa responde a um story da
// empresa ou marca a empresa no dela. Só de leitura, sem botão: não há o que configurar. A página diz quando ela aparece.
defineProps({
  nome: { type: String, required: true },
});

const { t } = useI18n();
const NS = 'AGENTS.JORNADA.PAGINA.STORIES';
const tituloId = `stories-${useId()}`;
const CASOS = [
  { chave: 'RESPOSTA', icone: 'i-lucide-reply' },
  { chave: 'MARCACAO', icone: 'i-lucide-at-sign' },
  { chave: 'PROXIMA', icone: 'i-lucide-heart-handshake' },
];
</script>

<template>
  <div
    data-linha="stories"
    role="group"
    :aria-labelledby="tituloId"
    class="flex items-start gap-3 p-5"
  >
    <span
      class="grid rounded-lg place-items-center size-9 shrink-0 bg-n-alpha-2"
      aria-hidden="true"
    >
      <span class="i-lucide-instagram size-5 text-n-slate-11" />
    </span>
    <div class="flex flex-col flex-1 min-w-0 gap-1">
      <h3 :id="tituloId" class="m-0 text-sm font-semibold text-n-slate-11">
        {{ t(`${NS}.TITULO`) }}
      </h3>
      <ul class="flex flex-col gap-2 p-0 m-0 mt-1 list-none">
        <li
          v-for="caso in CASOS"
          :key="caso.chave"
          class="flex items-start gap-2 text-sm text-n-slate-12"
        >
          <span
            :class="caso.icone"
            class="size-4 shrink-0 mt-0.5 text-n-slate-11"
            aria-hidden="true"
          />
          <span class="min-w-0 text-pretty">
            <strong class="font-semibold">
              {{ t(`${NS}.${caso.chave}`) }}
            </strong>
            {{ t(`${NS}.${caso.chave}_TEXTO`, { nome }) }}
          </span>
        </li>
      </ul>
    </div>
  </div>
</template>
