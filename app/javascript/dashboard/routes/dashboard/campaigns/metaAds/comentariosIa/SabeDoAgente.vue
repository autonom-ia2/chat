<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import Button from 'dashboard/components-next/button/Button.vue';
import GavetaSabeDosComentarios from 'dashboard/routes/dashboard/autonomia/agentes/components/pagina/GavetaSabeDosComentarios.vue';

// #3442 — mudar o que sabe o agente que responde, sem sair do cuidado. O que só responde comentários abre a mesma gaveta da
// página dele; o que também atende conversas abre a página dele, porque o que ele sabe vale para tudo o que atende. O
// alcance aparece antes do toque. Só para quem muda Agentes.
const props = defineProps({
  // { id, name, so_comentarios, lugares }, de quem responde (Painel `responders`); `lugares`: em quantos posts e anúncios.
  agente: { type: Object, required: true },
  // No passo 1 fica ao lado de "Trocar", com a mesma forma de botão; na tela do cuidado, como link embaixo da frase.
  emBotao: { type: Boolean, default: false },
  // 'post' ou 'anuncio': de onde a gaveta foi aberta.
  onde: { type: String, default: 'post' },
  // O cuidado tem "Arquivo para eu ler" (a escrita ligada e o cuidado gravado).
  comArquivo: { type: Boolean, default: false },
});
const emit = defineEmits(['soDeste']);

const { t } = useI18n();
const store = useStore();
const router = useRouter();
const { accountScopedRoute } = useAccount();
const podeMudar = usePermissionGranted('autonomia_manage');
const aberto = ref(false);
const abrindo = ref(false);
const falhas = ref(0);
const registro = computed(() =>
  store.getters['autonomiaAgents/getRecord'](props.agente.id)
);
const fontes = computed(() => store.getters['autonomiaSources/getSources']);
const lugares = computed(() => Number(props.agente.lugares) || 0);
const paginaDele = computed(() =>
  accountScopedRoute('autonomia_agent_panel', { agentId: props.agente.id })
);
const alcance = computed(() => {
  if (!props.agente.so_comentarios)
    return t('META_ADS_COMMENTS_AI.QUEM.KNOWS_ALL');
  return lugares.value > 1
    ? t('META_ADS_COMMENTS_AI.QUEM.KNOWS_REACH', { n: lugares.value })
    : '';
});

// Na segunda falha seguida, o aviso dá outro caminho: a página do agente.
const avisarFalha = () => {
  falhas.value += 1;
  if (falhas.value < 2) {
    useAlert(t('META_ADS_COMMENTS_AI.QUEM.KNOWS_ERROR'));
    return;
  }
  useAlert(t('META_ADS_COMMENTS_AI.QUEM.KNOWS_ERROR_AGAIN'), {
    type: 'link',
    to: paginaDele.value,
    message: t('META_ADS_COMMENTS_AI.QUEM.KNOWS_OPEN_PAGE'),
  });
};

const abrir = async () => {
  if (!props.agente.so_comentarios) {
    router.push(paginaDele.value);
    return;
  }
  if (abrindo.value) return;
  abrindo.value = true;
  try {
    await Promise.all([
      store.dispatch('autonomiaAgents/show', props.agente.id),
      store.dispatch('autonomiaSources/fetch', { agentId: props.agente.id }),
    ]);
    if (!registro.value) throw new Error('sem registro');
    falhas.value = 0;
    aberto.value = true;
  } catch {
    avisarFalha();
  } finally {
    abrindo.value = false;
  }
};
const fechar = () => {
  aberto.value = false;
  store.dispatch('autonomiaSources/stopPolling');
};
const irParaOArquivo = () => {
  fechar();
  emit('soDeste');
};
</script>

<template>
  <div v-if="podeMudar" class="flex flex-col gap-0.5">
    <Button
      type="button"
      data-ia-sabe
      :variant="emBotao ? 'faded' : 'link'"
      :color="emBotao ? 'slate' : 'blue'"
      icon="i-lucide-book-open-text"
      class="!min-h-11"
      :class="emBotao ? 'justify-center' : 'w-fit'"
      :is-loading="abrindo"
      :label="$t('META_ADS_COMMENTS_AI.QUEM.KNOWS')"
      @click="abrir"
    />
    <p
      v-if="alcance"
      data-ia-sabe-alcance
      class="m-0 text-sm leading-5 text-n-slate-11"
      :class="emBotao && 'text-center'"
    >
      {{ alcance }}
    </p>
    <GavetaSabeDosComentarios
      v-if="aberto && registro"
      :agente="registro"
      :fontes="fontes"
      do-cuidado
      :onde="onde"
      :com-arquivo="comArquivo"
      @fechar="fechar"
      @so-deste="irParaOArquivo"
    />
  </div>
</template>
