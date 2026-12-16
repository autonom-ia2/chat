<script setup>
import { computed, nextTick, onMounted, onUnmounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import PlanoNaPagina from '../../../agentes/components/pagina/PlanoNaPagina.vue';
import { mostraFaixa } from '../../../agentes/utils/planoDoContratado';
import { usePlanoDaProspeccao } from './usePlanoDaProspeccao';

// #3912 PR 3 — o plano da Prospecção nas telas onde se faz uma busca nova: os dias grátis contando, o OK, a pausa das
// buscas novas e o parar (a FaixaDoPlano e a JanelaDaCobranca dos contratados, com os textos da Prospecção). Quem não
// administra vê a mesma faixa sem botão, com o nome de quem administra e o recado.
// A busca recusada pela pausa (`recusadaPelaPausa`) relê o plano e pede o OK: quem administra vê a janela abrir, com a
// linha de que a busca não foi feita; quem não administra é levado até a faixa, que se destaca.
const props = defineProps({
  // 'tudo' (a faixa aqui, sempre), 'alto' (a faixa no alto da página, menos a linha discreta de quem já paga) ou 'fim'
  // (só essa linha, no fim da página; quem lê o plano e ouve a recusa é a do alto).
  parte: { type: String, default: 'tudo' },
  // A faixa só aparece depois de uma busca recusada pela pausa (a tela de conferir, que não é a porta da Prospecção).
  soNaRecusa: { type: Boolean, default: false },
});

const { t } = useI18n();
const papel = useMapGetter('getCurrentRole');
const isAdmin = computed(() => papel.value === 'administrator');
const {
  plano,
  carregar,
  atualizar,
  pedidoDoOk,
  lugar,
  ouvir,
  deixarDeOuvir,
  esquecerBusca,
  fonte,
} = usePlanoDaProspeccao();

const faixa = ref(null);
const caixa = ref(null);
const recusou = ref(false);
const destaque = ref(false);
const DESTAQUE_MS = 2000;
const ouve = props.parte !== 'fim';

const aparece = computed(() => {
  if (!mostraFaixa(plano.value)) return false;
  if (props.soNaRecusa && !recusou.value) return false;
  return props.parte === 'tudo' || props.parte === lugar.value;
});

onMounted(() => {
  if (!ouve) return;
  ouvir();
  carregar({ abrindo: true });
});

onUnmounted(() => {
  if (ouve) deixarDeOuvir();
});

watch(pedidoDoOk, async () => {
  if (!ouve) return;
  recusou.value = true;
  await nextTick();
  if (isAdmin.value && aparece.value) {
    faixa.value?.abrir('aceitar', { porBusca: true });
    return;
  }
  esquecerBusca();
  if (!aparece.value) return;
  useAlert(t('PROSPECCAO_PLANO.BUSCA_RECUSADA'));
  caixa.value?.scrollIntoView({ block: 'start', behavior: 'smooth' });
  caixa.value?.focus();
  destaque.value = true;
  setTimeout(() => {
    destaque.value = false;
  }, DESTAQUE_MS);
});
</script>

<!-- eslint-disable-next-line vue/no-root-v-if -->
<template>
  <div
    v-if="aparece"
    ref="caixa"
    data-plano-da-prospeccao
    :data-destaque="destaque || undefined"
    role="region"
    :aria-label="t('PROSPECCAO_PLANO.NOME')"
    tabindex="-1"
    class="flex flex-col gap-3 rounded-xl transition-shadow focus:outline-none"
    :class="destaque ? 'ring-2 ring-n-amber-9' : ''"
  >
    <PlanoNaPagina
      ref="faixa"
      :plano="plano"
      :nome="t('PROSPECCAO_PLANO.NOME')"
      :fonte="fonte"
      proprio="PROSPECCAO"
      @atualizado="atualizar"
      @fechada="esquecerBusca"
    />
  </div>
</template>
