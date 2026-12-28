<script setup>
// O botão "Ligar" da caixa WAHA (#3509) e da oficial com o Híbrido (#3748), no topo da conversa e na ficha do
// contato. Liga para o cliente da conversa pela caixa dela: ninguém digita número nem escolhe caixa. O servidor diz se dá para ligar (`destino`): a caixa com a
// chave ligada e o motor que liga ("place" em callsFeatures). Sem isso, o botão não aparece. Na ficha, liga pela conversa mais
// recente do contato numa caixa que liga; sem conversa assim, não aparece (o painel nunca cria conversa).
// Enquanto chama, vira "Chamando…"; em ligação, "Na ligação" (abre o cartão). Com outra ligação em andamento, uma
// linha embaixo diz com quem e leva até ela (JaEmLigacao), sem modal.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import NextButton from 'dashboard/components-next/button/Button.vue';
import LigacoesWahaAPI from 'dashboard/api/ligacoesWaha';
import { useLigacoesWahaStore } from 'dashboard/stores/ligacoesWaha';
import JaEmLigacao from './JaEmLigacao.vue';
import { ESTADOS } from './estados';

const props = defineProps({
  // A conversa aberta (display id), no topo da conversa.
  conversaId: { type: [Number, String], default: null },
  // O contato, na ficha.
  contatoId: { type: [Number, String], default: null },
  // { nome, telefone, avatar }, para o cartão.
  contato: { type: Object, required: true },
  lg: { type: Boolean, default: false },
  // #4260: no computador, com a coluna da conversa estreita, só o ícone.
  compacto: { type: Boolean, default: false },
});

const { t } = useI18n();
const store = useStore();
const ligacoes = useLigacoesWahaStore();
const tx = chave => t(`LIGACAO_NO_PAINEL.CARTAO.SAIDA.${chave}`);

// A conta tem ligações pelo painel em alguma caixa (a WAHA, ou a oficial com o Híbrido que liga, #3748): sem isso,
// nem pergunta ao servidor.
const contaLiga = computed(() =>
  store.getters['inboxes/getInboxes'].some(
    caixa => caixa.waha_ligacoes_na_conta || caixa.ligar_pelo_hibrido
  )
);

const destino = ref(null);
let rodada = 0;
const perguntar = async () => {
  rodada += 1;
  const daRodada = rodada;
  destino.value = null;
  if (!contaLiga.value || !(props.conversaId || props.contatoId)) return;
  try {
    const { data } = await LigacoesWahaAPI.destino({
      conversationId: props.conversaId,
      contactId: props.conversaId ? null : props.contatoId,
    });
    if (daRodada === rodada && data?.pode_ligar) destino.value = data;
  } catch (_) {
    // Sem resposta, sem botão: o painel segue como antes.
  }
};
watch(() => [props.conversaId, props.contatoId, contaLiga.value], perguntar, {
  immediate: true,
});

const desta = computed(() =>
  ligacoes.ligacoes.find(
    l =>
      l.saida &&
      String(l.conversationDisplayId) === String(destino.value?.conversation_id)
  )
);
const naLigacao = computed(() =>
  [ESTADOS.EM_LIGACAO, ESTADOS.RECONECTANDO].includes(desta.value?.estado)
);
const chamando = computed(
  () => !naLigacao.value && ligacoes.emCurso && ligacoes.emCurso === desta.value
);

// Outra ligação em andamento com esta pessoa, ou uma tocando para ela: uma de cada vez.
const outra = computed(() => {
  if (ligacoes.emCurso)
    return ligacoes.emCurso === desta.value ? null : ligacoes.emCurso;
  return ligacoes.ligacoes.find(l => l.estado === ESTADOS.TOCANDO) || null;
});
const avisar = ref(false);
watch(outra, agora => {
  if (!agora) avisar.value = false;
});

const caixa = computed(
  () => store.getters['inboxes/getInbox'](destino.value?.inbox_id)?.name || ''
);

const rotulo = computed(() => {
  if (naLigacao.value) return tx('NA_LIGACAO');
  return chamando.value ? tx('CHAMANDO_BOTAO') : tx('LIGAR');
});

const ligar = () => {
  if (desta.value && (naLigacao.value || chamando.value)) {
    ligacoes.mudar(desta.value.id, { pequeno: false });
    return;
  }
  if (outra.value) {
    avisar.value = true;
    return;
  }
  // Um cartão antigo desta conversa (não atendeu, caiu) dá lugar à ligação nova.
  if (desta.value) ligacoes.remover(desta.value.id);
  ligacoes.pedirLigacao({
    ref: crypto.randomUUID(),
    conversationDisplayId: destino.value.conversation_id,
    inboxId: destino.value.inbox_id,
    caixa: caixa.value,
    contato: { ...props.contato, contatoId: props.contatoId },
  });
};

const abrirAOutra = () => {
  ligacoes.mudar(outra.value.id, { pequeno: false });
  avisar.value = false;
};
</script>

<!-- eslint-disable-next-line vue/no-root-v-if -->
<template>
  <div v-if="destino" class="relative">
    <NextButton
      v-tooltip.bottom="naLigacao || chamando ? '' : tx('DICA_DO_BOTAO')"
      :label="rotulo"
      :aria-label="rotulo"
      :icon="
        naLigacao
          ? 'i-ph-phone-call-fill'
          : chamando
            ? 'i-ph-phone-outgoing-bold'
            : 'i-ph-phone-bold'
      "
      :color="naLigacao || chamando ? 'teal' : 'slate'"
      faded
      :size="lg ? 'lg' : 'sm'"
      class="whitespace-nowrap"
      :class="compacto && 'xl:!w-8 xl:!px-0'"
      data-ligar="waha"
      @click="ligar"
    >
      <span class="truncate" :class="compacto && 'xl:hidden'">
        {{ rotulo }}
      </span>
    </NextButton>
    <JaEmLigacao
      v-if="avisar && outra"
      class="absolute right-0 xl:right-auto xl:left-0 top-full z-40 mt-2 w-max max-w-[min(20rem,calc(100vw-1.5rem))]"
      :nome-atual="outra.contato.nome"
      :tocando="outra.estado === ESTADOS.TOCANDO"
      @ir-para-ligacao="abrirAOutra"
    />
  </div>
</template>
