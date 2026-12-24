<script setup>
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';

// #4066 — o botão que abre o seletor de arquivo, para o rodapé da gaveta: fica à vista enquanto a lista de PDFs é o caminho
// principal. Quem usa recebe `arquivo` com o File escolhido. Sem lista, quem convida é a área grande (SoltarPdf.vue).
const emit = defineEmits(['arquivo']);

const SO_PDF = '.pdf,application/pdf';

const { t } = useI18n();
const tp = chave => t(`RELACIONAMENTOS_CARTEIRA.PDF.${chave}`);
const seletor = ref(null);

const aoEscolher = evento => {
  const [arquivo] = evento.target.files;
  if (arquivo) emit('arquivo', arquivo);
  // Deixa escolher o mesmo arquivo de novo depois de um erro.
  evento.target.value = '';
};
</script>

<template>
  <div class="flex">
    <Button
      outline
      size="lg"
      icon="i-lucide-folder-open"
      class="w-full font-medium bg-n-blue-2 sm:w-auto"
      data-carteira="escolher-pdf"
      @click="seletor.click()"
    >
      <span class="sm:hidden">{{ tp('DO_CELULAR') }}</span>
      <span class="hidden sm:inline">{{ tp('DO_COMPUTADOR') }}</span>
    </Button>
    <input
      ref="seletor"
      type="file"
      class="sr-only"
      tabindex="-1"
      aria-hidden="true"
      :accept="SO_PDF"
      @change="aoEscolher"
    />
  </div>
</template>
