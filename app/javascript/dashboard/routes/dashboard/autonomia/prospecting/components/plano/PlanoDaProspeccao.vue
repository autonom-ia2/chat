<script setup>
import { computed, nextTick, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import PlanoNaPagina from '../../../agentes/components/pagina/PlanoNaPagina.vue';
import { mostraFaixa } from '../../../agentes/utils/planoDoContratado';
import { usePlanoDaProspeccao } from './usePlanoDaProspeccao';

// #3912 PR 3 — o plano da Prospecção no alto das telas onde se faz uma busca nova: os dias grátis contando, o OK, a
// pausa das buscas novas e o parar (a FaixaDoPlano e a JanelaDaCobranca dos contratados, com os textos da Prospecção).
// Quem não administra vê a mesma faixa sem botão, com o nome de quem administra e o recado.
// A busca recusada pela pausa (`recusadaPelaPausa`) relê o plano e pede o OK: quem administra vê a janela abrir;
// quem não administra é levado até a faixa, com o recado pronto.
const { t } = useI18n();
const papel = useMapGetter('getCurrentRole');
const isAdmin = computed(() => papel.value === 'administrator');
const { plano, carregar, atualizar, pedidoDoOk, fonte } =
  usePlanoDaProspeccao();

const faixa = ref(null);
const caixa = ref(null);
const aparece = computed(() => mostraFaixa(plano.value));

onMounted(() => carregar({ doZero: true }));

watch(pedidoDoOk, async () => {
  await nextTick();
  if (!aparece.value) return;
  if (isAdmin.value) {
    faixa.value?.abrir('aceitar');
    return;
  }
  caixa.value?.scrollIntoView({ block: 'start', behavior: 'smooth' });
  caixa.value?.focus();
});
</script>

<template>
  <div
    v-if="aparece"
    ref="caixa"
    data-plano-da-prospeccao
    tabindex="-1"
    class="flex flex-col gap-3 rounded-xl focus:outline-none"
  >
    <PlanoNaPagina
      ref="faixa"
      :plano="plano"
      :nome="t('PROSPECCAO_PLANO.NOME')"
      :fonte="fonte"
      proprio="PROSPECCAO"
      @atualizado="atualizar"
    />
  </div>
</template>
