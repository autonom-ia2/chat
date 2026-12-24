<script setup>
// #2202 — as abas da lista com a chave lista_quem_espera: "Minhas" e "Para pegar" com
// contador, "Todas" sem (o número de todas não ajuda a decidir nada). As abas que a
// pessoa vê são as de hoje (permissões e funções personalizadas, #1800).
// Teclado do padrão WAI-ARIA de abas: setas trocam de aba (com ativação automática), Home e
// End vão à primeira e à última; só a aba escolhida entra no Tab (tabindex móvel).
import { computed, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import wootConstants from 'dashboard/constants/globals';

const props = defineProps({
  items: { type: Array, default: () => [] },
  activeTab: { type: String, default: wootConstants.ASSIGNEE_TYPE.ME },
  // id do painel que as abas controlam (a lista de conversas).
  painelId: { type: String, default: '' },
  // #4087: com esta aba vazia, o "é aqui" do Guia acende a que tem conversa.
  guiaAbre: { type: String, default: undefined },
});
const emit = defineEmits(['chatTabChange']);
const { t } = useI18n();

const { ME, UNASSIGNED, ALL } = wootConstants.ASSIGNEE_TYPE;
const NOMES = { [ME]: 'MINHAS', [UNASSIGNED]: 'PARA_PEGAR', [ALL]: 'TODAS' };

const abas = computed(() =>
  props.items.map(item => ({
    key: item.key,
    nome: NOMES[item.key]
      ? t(`LISTA_DE_CONVERSAS.ABAS.${NOMES[item.key]}`)
      : item.name,
    // #3901: contagem que falhou (null) vira "—", nunca "0".
    contador: item.key === ALL ? null : (item.count ?? '—'),
    guiaAbre:
      item.count > 0 && item.key !== props.activeTab
        ? props.guiaAbre
        : undefined,
  }))
);

const idDaAba = key => `lista-aba-${key}`;
// Se a aba escolhida não está entre as visíveis, a primeira fica no Tab.
const abaNoTab = computed(() =>
  abas.value.some(aba => aba.key === props.activeTab)
    ? props.activeTab
    : abas.value[0]?.key
);
const botoes = ref([]);

const escolher = key => {
  if (key !== props.activeTab) emit('chatTabChange', key);
};

const DESLOCAMENTO = { ArrowRight: 1, ArrowLeft: -1 };
const destinoDaTecla = (tecla, indice, total) => {
  if (tecla === 'Home') return 0;
  if (tecla === 'End') return total - 1;
  if (!DESLOCAMENTO[tecla]) return null;
  // Em RTL a seta da direita volta: a ordem visual se inverte.
  const rtl = getComputedStyle(botoes.value[indice]).direction === 'rtl';
  const passo = rtl ? -DESLOCAMENTO[tecla] : DESLOCAMENTO[tecla];
  return (indice + passo + total) % total;
};

const teclar = async (evento, indice) => {
  const destino = destinoDaTecla(evento.key, indice, abas.value.length);
  if (destino === null) return;
  evento.preventDefault();
  escolher(abas.value[destino].key);
  await nextTick();
  botoes.value[destino]?.focus();
};
</script>

<template>
  <div
    role="tablist"
    :aria-label="t('LISTA_DE_CONVERSAS.ABAS.ARIA')"
    class="flex items-end gap-5 px-4 border-b border-n-weak"
    data-lista-abas
  >
    <button
      v-for="(aba, indice) in abas"
      :id="idDaAba(aba.key)"
      :key="aba.key"
      ref="botoes"
      type="button"
      role="tab"
      :aria-selected="aba.key === activeTab"
      :aria-controls="painelId || undefined"
      :tabindex="aba.key === abaNoTab ? 0 : -1"
      :data-aba="aba.key"
      :data-guia-abre="aba.guiaAbre"
      class="relative flex items-center gap-1.5 px-0 text-sm bg-transparent border-0 min-h-11 after:absolute after:inset-x-0 after:bottom-0 after:h-0.5 after:rounded-full"
      :class="
        aba.key === activeTab
          ? 'font-medium text-n-blue-11 after:bg-n-brand'
          : 'text-n-slate-11 hover:text-n-slate-12 after:bg-transparent'
      "
      @click="escolher(aba.key)"
      @keydown="teclar($event, indice)"
    >
      {{ aba.nome }}
      <span
        v-if="aba.contador !== null"
        class="px-1.5 text-xs font-medium rounded-full min-w-5 h-5 inline-flex items-center justify-center tabular-nums"
        :class="
          aba.key === activeTab
            ? 'bg-n-blue-3 text-n-blue-11'
            : 'bg-n-alpha-1 text-n-slate-11'
        "
      >
        <template v-if="aba.contador === '—'">
          <span aria-hidden="true">{{ aba.contador }}</span>
          <span class="sr-only">{{
            t('LISTA_DE_CONVERSAS.ABAS.SEM_NUMERO')
          }}</span>
        </template>
        <template v-else>{{ aba.contador }}</template>
      </span>
    </button>
  </div>
</template>
