<script setup>
// #3561: as mensagens da conversa não vieram (erro no servidor, internet caída). No lugar do carregando que girava
// para sempre: o que houve, em palavras simples, e o conserto andando sozinho. Tenta de novo em esperas que crescem
// até um minuto, enquanto a conversa estiver aberta; o botão adianta a próxima tentativa.
import { ref, onMounted, onBeforeUnmount } from 'vue';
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
let tentativas = 0;
let relogio = null;
let desmontado = false;

const pararRelogio = () => {
  clearInterval(relogio);
  relogio = null;
};

const tentarAgora = async () => {
  if (tentando.value) return;
  pararRelogio();
  tentando.value = true;
  const carregou = await store.dispatch(
    'tentarHistoricoDeNovo',
    props.conversationId
  );
  tentando.value = false;
  // Carregou: a conversa deixa de estar marcada e este aviso sai da tela.
  if (carregou || desmontado) return;
  tentativas += 1;
  // eslint-disable-next-line no-use-before-define
  agendar();
};

const agendar = () => {
  faltam.value = ESPERAS[Math.min(tentativas, ESPERAS.length - 1)];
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
      <p class="text-sm font-medium text-n-slate-12">
        {{ t('CONVERSA_CANAL.HISTORICO_QUE_NAO_ABRIU.TITULO') }}
      </p>
      <p class="text-sm text-n-slate-11">
        {{
          podeResponder
            ? t('CONVERSA_CANAL.HISTORICO_QUE_NAO_ABRIU.TEXTO_PODE_RESPONDER')
            : t('CONVERSA_CANAL.HISTORICO_QUE_NAO_ABRIU.TEXTO')
        }}
      </p>
    </div>
    <Button
      sm
      color="slate"
      icon="i-lucide-refresh-cw"
      class="min-h-11"
      :is-loading="tentando"
      :disabled="tentando"
      :label="t('CONVERSA_CANAL.HISTORICO_QUE_NAO_ABRIU.TENTAR_AGORA')"
      data-tentar-agora
      @click="tentarAgora"
    />
    <p class="text-xs text-n-slate-10" aria-hidden="true" data-proxima>
      {{
        tentando
          ? t('CONVERSA_CANAL.HISTORICO_QUE_NAO_ABRIU.TENTANDO')
          : t('CONVERSA_CANAL.HISTORICO_QUE_NAO_ABRIU.PROXIMA', {
              segundos: faltam,
            })
      }}
    </p>
  </div>
</template>
