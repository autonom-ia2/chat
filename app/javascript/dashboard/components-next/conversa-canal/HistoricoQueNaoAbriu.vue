<script setup>
// #3561: as mensagens da conversa não vieram (erro no servidor, internet caída). No lugar do carregando que girava
// para sempre: o que houve, em palavras simples, e o conserto andando sozinho. Tenta de novo em esperas que crescem
// até um minuto, enquanto a conversa estiver aberta; o botão adianta a próxima tentativa.
import { computed, ref, onMounted, onBeforeUnmount } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'dashboard/composables/store';
import Icon from 'next/icon/Icon.vue';
import Button from 'next/button/Button.vue';

const props = defineProps({
  conversationId: { type: Number, required: true },
  podeResponder: { type: Boolean, default: false },
});

// Segundos até a próxima tentativa; depois da última, fica nela.
const ESPERAS = [5, 10, 20, 40, 60];

const { t } = useI18n();
const store = useStore();

const tentando = ref(false);
const faltam = ref(ESPERAS[0]);
const tentativas = ref(0);
// Depois de um toque que não resolveu, a linha de baixo diz que ainda não abriu: o botão não parece quebrado.
const falhouNoToque = ref(false);
// O leitor de tela só ouve o que veio de um toque: a tentativa sozinha, de minuto em minuto, interromperia quem digita.
const tentandoPeloToque = ref(false);
// Umas cinco tentativas (cerca de dois minutos) sem abrir: não é mais coisa de segundos, e o aviso diz quem resolve.
const demorando = computed(() => tentativas.value >= 4);
let relogio = null;
let desmontado = false;

const texto = computed(() => {
  if (demorando.value) {
    return props.podeResponder
      ? t(
          'CONVERSA_CANAL.HISTORICO_QUE_NAO_ABRIU.TEXTO_DEMORANDO_PODE_RESPONDER'
        )
      : t('CONVERSA_CANAL.HISTORICO_QUE_NAO_ABRIU.TEXTO_DEMORANDO');
  }
  return props.podeResponder
    ? t('CONVERSA_CANAL.HISTORICO_QUE_NAO_ABRIU.TEXTO_PODE_RESPONDER')
    : t('CONVERSA_CANAL.HISTORICO_QUE_NAO_ABRIU.TEXTO');
});
const proxima = computed(() => {
  if (tentando.value)
    return t('CONVERSA_CANAL.HISTORICO_QUE_NAO_ABRIU.TENTANDO');
  const segundos = { segundos: faltam.value };
  // Demorando, o texto de cima já diz que não abriu.
  return falhouNoToque.value && !demorando.value
    ? t(
        'CONVERSA_CANAL.HISTORICO_QUE_NAO_ABRIU.AINDA_NAO',
        segundos,
        faltam.value
      )
    : t(
        'CONVERSA_CANAL.HISTORICO_QUE_NAO_ABRIU.PROXIMA',
        segundos,
        faltam.value
      );
});

const pararRelogio = () => {
  clearInterval(relogio);
  relogio = null;
};

const tentarAgora = async ({ peloToque = false } = {}) => {
  if (tentando.value) return;
  pararRelogio();
  tentando.value = true;
  tentandoPeloToque.value = peloToque;
  falhouNoToque.value = false;
  const carregou = await store.dispatch(
    'tentarHistoricoDeNovo',
    props.conversationId
  );
  tentando.value = false;
  tentandoPeloToque.value = false;
  // Carregou: a conversa deixa de estar marcada e este aviso sai da tela.
  if (carregou || desmontado) return;
  tentativas.value += 1;
  falhouNoToque.value = peloToque;
  // eslint-disable-next-line no-use-before-define
  agendar();
};

const agendar = () => {
  faltam.value = ESPERAS[Math.min(tentativas.value, ESPERAS.length - 1)];
  relogio = setInterval(() => {
    faltam.value -= 1;
    if (faltam.value <= 0) tentarAgora();
  }, 1000);
};

onMounted(agendar);
onBeforeUnmount(() => {
  desmontado = true;
  pararRelogio();
});
</script>

<template>
  <div
    class="flex flex-col items-center gap-3 w-full max-w-md mx-auto my-2 px-5 py-4 rounded-xl bg-n-solid-2 outline outline-1 outline-n-weak text-center"
    data-historico-que-nao-abriu
  >
    <span
      class="flex items-center justify-center size-10 rounded-full bg-n-amber-3 text-n-amber-11"
    >
      <Icon icon="i-lucide-message-square-warning" class="size-5" />
    </span>
    <div role="status" class="flex flex-col gap-1">
      <p class="text-base font-medium text-n-slate-12">
        {{ t('CONVERSA_CANAL.HISTORICO_QUE_NAO_ABRIU.TITULO') }}
      </p>
      <p class="text-sm text-n-slate-11">
        {{ texto }}
      </p>
      <!-- A contagem fica fora do leitor de tela (mudaria a cada segundo); o toque e a falha dele são anunciados. -->
      <span v-if="tentando && tentandoPeloToque" class="sr-only">
        {{ t('CONVERSA_CANAL.HISTORICO_QUE_NAO_ABRIU.TENTANDO') }}
      </span>
      <span v-else-if="falhouNoToque" class="sr-only">
        {{ t('CONVERSA_CANAL.HISTORICO_QUE_NAO_ABRIU.AINDA_NAO_CURTO') }}
      </span>
    </div>
    <Button
      sm
      color="slate"
      icon="i-lucide-refresh-cw"
      class="min-h-11"
      :is-loading="tentando"
      :label="t('CONVERSA_CANAL.HISTORICO_QUE_NAO_ABRIU.TENTAR_AGORA')"
      data-tentar-agora
      @click="tentarAgora({ peloToque: true })"
    />
    <p class="text-xs text-n-slate-11" aria-hidden="true" data-proxima>
      {{ proxima }}
    </p>
  </div>
</template>
