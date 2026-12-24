<script setup>
import { computed, nextTick, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import Button from 'dashboard/components-next/button/Button.vue';
import { isFixedPanelOpen } from 'dashboard/composables/useFixedPanelState';
import { usePassosDoGuia } from 'dashboard/composables/usePassosDoGuia';
import { useGuiaDescoberta } from './useGuiaDescoberta';
import { useTelaDeConversa } from 'dashboard/components-next/sidebar/useTelaDeConversa';
import { cantoOcupadoPelaTela } from './cantoDaBolinha';
import GuideDot from './GuideDot.vue';
import { useAvisosDoGuia } from './useAvisosDoGuia';
import { SITUACOES, useVozDoGuia } from './voz/useVozDoGuia';

// Botão flutuante do "Guia da Plataforma", SÓ NO CELULAR (md:hidden). No computador a
// entrada fica no pé da barra lateral (GuideSidebarEntry, #697): um botão flutuante no
// canto cobria paginação e a última linha das listas. No celular não há barra lateral
// fixa, então fica a bolinha azul de 44 px, sem balão (na tela pequena ele cobriria o
// conteúdo); o ponto avisa até a primeira abertura.
// #646 — a fixed panel (e.g. the CRM card drawer, CardGaveta) can share this same bottom-right corner;
// `isFixedPanelOpen` lifts the launcher above that panel's footer instead of letting
// it cover the footer's buttons.
const { guiaDisponivel, painelAberto, mostrarPonto, alternarGuia } =
  useGuiaDescoberta();

// #935 — a bolinha conta os avisos novos, e o nome do botão diz quantos.
const { t } = useI18n();
const { quantidade: avisosNovos, carregar: carregarAvisos } = useAvisosDoGuia();
const accountId = useMapGetter('getCurrentAccountId');
const rotulo = computed(() =>
  avisosNovos.value > 0
    ? t(
        'AUTONOMIA_GUIDE.AVISOS.LAUNCHER_LABEL',
        { count: avisosNovos.value },
        avisosNovos.value
      )
    : t('AUTONOMIA_GUIDE.LAUNCHER_LABEL')
);
onMounted(carregarAvisos);
watch(accountId, carregarAvisos);

// #3192 — na conversa aberta e nas telas que avisam que o canto é delas
// (cantoDaBolinha.js: a criação de agente com caixa de envio), o canto de baixo
// à direita é do botão de enviar: a bolinha some. Na conversa, o Guia fica no
// cabeçalho (GuiaNoCabecalho).
const telaDeConversa = useTelaDeConversa();
const { passos } = usePassosDoGuia();
const { estado: voz } = useVozDoGuia();
const cantoOcupado = computed(
  () => telaDeConversa.value || cantoOcupadoPelaTela.value
);

const showLauncher = computed(
  () =>
    guiaDisponivel.value &&
    !painelAberto.value &&
    !cantoOcupado.value &&
    // #4084: a barra do passo a passo já é a entrada do Guia; #4086: a da voz também.
    !passos.value &&
    voz.situacao === SITUACOES.DESLIGADA
);

const launcherRef = ref(null);

// O painel acabou de fechar: o foco volta para cá, senão ele fica no nada e
// quem usa teclado recomeça do topo da página. Segue o painel, e não a
// visibilidade da bolinha: ela também volta ao sair da conversa (#3192), e
// trocar de tela não pode roubar o foco. Não roda na montagem.
watch(painelAberto, async (aberto, antes) => {
  if (aberto || !antes) return;
  await nextTick();
  if (showLauncher.value) launcherRef.value?.$el?.focus();
});
</script>

<template>
  <div
    v-if="showLauncher"
    class="md:hidden fixed ltr:right-4 rtl:left-4 z-50 transition-[bottom] duration-200 ease-out"
    :class="isFixedPanelOpen ? 'bottom-24' : 'bottom-4'"
  >
    <div class="relative">
      <Button
        ref="launcherRef"
        data-guia-abrir
        icon="i-lucide-circle-help"
        :title="rotulo"
        :aria-label="rotulo"
        color="blue"
        no-animation
        class="!size-11 !rounded-full shadow-md hover:shadow-lg"
        @click="alternarGuia"
      />
      <GuideDot v-if="avisosNovos > 0 || mostrarPonto" :numero="avisosNovos" />
    </div>
  </div>
  <template v-else />
</template>
