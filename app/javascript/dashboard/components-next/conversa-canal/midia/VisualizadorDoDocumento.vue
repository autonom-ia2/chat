<script setup>
// O PDF aberto dentro do painel (#3466), como a foto e o vídeo: toca no cartão e ele
// aparece por cima da conversa, sem baixar, no visualizador do próprio navegador
// (páginas, zoom, busca). Em cima, a nossa barra: o nome, quem mandou e quando,
// Baixar e Fechar. Escura nos dois temas, para emendar com a do navegador. Esc fecha
// (enquanto o teclado está na nossa barra: dentro do PDF quem ouve é o navegador).
// Foto mandada como documento não passa aqui: abre na galeria, com zoom e girar.
import { computed, onBeforeUnmount, onMounted, ref, useTemplateRef } from 'vue';
import { useI18n } from 'vue-i18n';
import Icon from 'next/icon/Icon.vue';
import { enderecoParaBaixar } from './enderecoParaBaixar';

const props = defineProps({
  anexo: { type: Object, required: true },
  nome: { type: String, required: true },
  // "Maria • 7 de dez. de 2026, 14:32": quem mandou e quando, já escrito.
  detalhe: { type: String, default: '' },
  // Aberto pelo teclado, o foco vai para o Fechar; pelo mouse, para a janela (sem anel).
  peloTeclado: { type: Boolean, default: false },
});

const emit = defineEmits(['fechar']);
const { t } = useI18n();

// PDF grande demora a aparecer: o aviso fica até o navegador terminar e, se passar de
// alguns segundos, oferece baixar (nunca uma tela parada sem saída).
const DEMORA_MS = 8000;
const carregado = ref(false);
const demorando = ref(false);
let relogio = null;

const linkDeBaixar = computed(() => enderecoParaBaixar(props.anexo.dataUrl));

const janela = useTemplateRef('janela');
const botaoBaixar = useTemplateRef('botaoBaixar');
const botaoFechar = useTemplateRef('botaoFechar');

const fechar = () => emit('fechar');
// O Esc é nosso enquanto a janela está aberta: marcado, os outros ouvintes o ignoram.
const aoTeclar = evento => {
  if (evento.key !== 'Escape') return;
  evento.preventDefault();
  fechar();
};

// Foco preso: duas sentinelas nas pontas devolvem o Tab para dentro (o PDF é um
// quadro do navegador, e o Tab que sai dele não passa por um ouvinte nosso). Na volta
// (Shift+Tab), o último da janela: o Baixar do "demorando" ou o próprio PDF.
const irAoFim = () =>
  (
    janela.value?.querySelector('[data-baixar-quando-demora]') ||
    janela.value?.querySelector('[data-pdf-aberto]') ||
    botaoFechar.value
  )?.focus();
const voltarAoInicio = () => botaoBaixar.value?.focus();

onMounted(() => {
  window.addEventListener('keydown', aoTeclar);
  (props.peloTeclado ? botaoFechar : janela).value?.focus();
  relogio = setTimeout(() => {
    demorando.value = !carregado.value;
  }, DEMORA_MS);
});
onBeforeUnmount(() => {
  window.removeEventListener('keydown', aoTeclar);
  clearTimeout(relogio);
});
</script>

<template>
  <Teleport to="body">
    <div
      ref="janela"
      role="dialog"
      aria-modal="true"
      :aria-label="nome"
      tabindex="-1"
      class="fixed inset-0 z-[10000] flex flex-col bg-[#161717] outline-none"
      data-visualizador-do-documento
    >
      <span tabindex="0" @focus="irAoFim" />
      <header
        class="flex items-center gap-3 h-16 px-3 sm:px-5 flex-shrink-0 bg-[#1D1F1F] border-b border-white/10"
      >
        <svg
          viewBox="0 0 26 32"
          class="w-[22px] h-7 flex-shrink-0 text-[#E2453C]"
          aria-hidden="true"
        >
          <path
            d="M3 0h14l9 9v20a3 3 0 0 1-3 3H3a3 3 0 0 1-3-3V3a3 3 0 0 1 3-3Z"
            fill="currentColor"
          />
          <path d="M17 0v6a3 3 0 0 0 3 3h6Z" fill="white" fill-opacity="0.35" />
        </svg>
        <div class="flex flex-col flex-1 min-w-0">
          <span
            class="truncate text-[15px] leading-5 font-medium text-[#FAFAFA]"
            :title="nome"
          >
            {{ nome }}
          </span>
          <span
            v-if="detalhe"
            class="truncate text-[13px] leading-4 text-[#A7A8A8]"
          >
            {{ detalhe }}
          </span>
        </div>
        <a
          ref="botaoBaixar"
          :href="linkDeBaixar"
          :download="nome"
          class="flex items-center gap-2 h-11 px-4 flex-shrink-0 rounded-full text-[15px] text-[#FAFAFA] hover:bg-white/10 outline-none focus-visible:outline focus-visible:outline-2 focus-visible:outline-[#6FD07E]"
          :aria-label="t('CONVERSA_CANAL.MIDIA.BAIXAR', { nome })"
          data-baixar-no-visualizador
        >
          <Icon icon="i-ph-download-simple" class="size-6" />
          <span class="hidden sm:inline">
            {{ t('CONVERSA_CANAL.DOCUMENTO.BAIXAR') }}
          </span>
        </a>
        <button
          ref="botaoFechar"
          type="button"
          class="grid place-content-center size-11 flex-shrink-0 rounded-full text-[#FAFAFA] hover:bg-white/10 outline-none focus-visible:outline focus-visible:outline-2 focus-visible:outline-[#6FD07E]"
          :aria-label="t('CONVERSA_CANAL.MIDIA.FECHAR')"
          data-fechar-visualizador
          @click="fechar"
        >
          <Icon icon="i-ph-x" class="size-6" />
        </button>
      </header>

      <main class="relative flex-1 min-h-0">
        <iframe
          :src="anexo.dataUrl"
          :title="nome"
          class="size-full border-0 bg-white"
          data-pdf-aberto
          @load="carregado = true"
        />
        <div
          v-if="!carregado"
          class="absolute inset-0 flex flex-col items-center justify-center gap-4 px-6 text-center bg-[#161717]"
          role="status"
          data-abrindo-documento
        >
          <span
            class="size-10 rounded-full border-4 border-[#25D366]/25 border-t-[#25D366] animate-spin"
            aria-hidden="true"
          />
          <p class="m-0 text-[15px] text-[#FAFAFA]">
            {{ t('CONVERSA_CANAL.DOCUMENTO.ABRINDO') }}
          </p>
          <template v-if="demorando">
            <p class="m-0 max-w-sm text-[14px] text-[#A7A8A8]">
              {{ t('CONVERSA_CANAL.DOCUMENTO.DEMORANDO') }}
            </p>
            <a
              :href="linkDeBaixar"
              :download="nome"
              class="flex items-center gap-2 h-11 px-5 rounded-full bg-[#1DAA61] text-white text-[15px] font-medium hover:bg-[#178F51] outline-none focus-visible:outline focus-visible:outline-2 focus-visible:outline-[#6FD07E]"
              data-baixar-quando-demora
            >
              <Icon icon="i-ph-download-simple" class="size-5" />
              {{ t('CONVERSA_CANAL.DOCUMENTO.BAIXAR') }}
            </a>
          </template>
        </div>
      </main>
      <span tabindex="0" @focus="voltarAoInicio" />
    </div>
  </Teleport>
</template>
