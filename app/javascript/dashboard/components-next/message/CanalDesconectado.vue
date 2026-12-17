<script setup>
// #3980: a mensagem não saiu porque o canal perdeu a conexão com a Meta. Enquanto ele pede reconexão, reenviar falha
// igual: a saída é reconectar (o administrador ou quem tem integration_manage, como no servidor, e abre a tela do canal)
// ou pedir a quem cuida da conta. Quando o canal volta, a saída é enviar de novo. A ação que resolve vem em azul.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Icon from 'next/icon/Icon.vue';
import { useMapGetter } from 'dashboard/composables/store';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import { usePodeAbrir } from 'dashboard/components-next/sidebar/fork/usePodeAbrir';
import { INTEGRATION_MANAGE_PERMISSION } from 'dashboard/constants/permissions';

const props = defineProps({
  inboxId: { type: Number, required: true },
  pedeReconexao: { type: Boolean, default: false },
  podeReenviar: { type: Boolean, default: false },
  // Passou da janela de um dia da Meta: nem depois de reconectar dá para reenviar.
  antiga: { type: Boolean, default: false },
  reenviando: { type: Boolean, default: false },
});

const emit = defineEmits(['retry']);

const { t } = useI18n();
const accountId = useMapGetter('getCurrentAccountId');
const temPermissao = usePermissionGranted(INTEGRATION_MANAGE_PERMISSION);
const { podeAbrir } = usePodeAbrir();

const telaDoCanal = computed(() => ({
  name: 'settings_inbox_show',
  params: { accountId: accountId.value, inboxId: props.inboxId },
}));
const podeReconectar = computed(
  () => temPermissao.value && podeAbrir(telaDoCanal.value)
);

const oQueFazer = computed(() => {
  if (props.pedeReconexao && props.antiga) {
    return podeReconectar.value
      ? t('ERRO_DA_META.RECONEXAO.ANTIGA_QUEM_PODE')
      : t('ERRO_DA_META.RECONEXAO.ANTIGA_PECA');
  }
  if (props.pedeReconexao) {
    return podeReconectar.value
      ? t('ERRO_DA_META.RECONEXAO.QUEM_PODE')
      : t('ERRO_DA_META.CANAL_DESCONECTADO.FAZER');
  }
  if (!props.podeReenviar) return t('ERRO_DA_META.RECONEXAO.ANTIGA');
  return podeReconectar.value
    ? t('ERRO_DA_META.RECONEXAO.VOLTOU_QUEM_PODE')
    : t('ERRO_DA_META.RECONEXAO.VOLTOU');
});
const mostraCanal = computed(
  () => podeReconectar.value && (props.pedeReconexao || props.podeReenviar)
);
</script>

<template>
  <div class="flex flex-col items-start gap-1.5 max-w-full min-w-0 pl-5">
    <p class="mb-0 max-w-full min-w-0 text-n-slate-12 [overflow-wrap:anywhere]">
      <span class="font-medium">{{ t('ERRO_DA_META.O_QUE_FAZER') }}</span>
      {{ oQueFazer }}
    </p>
    <div v-if="podeReenviar || mostraCanal" class="flex flex-wrap gap-2">
      <button
        v-if="podeReenviar"
        type="button"
        :disabled="reenviando"
        class="inline-flex items-center gap-1.5 min-h-11 px-3 rounded-lg bg-n-brand text-white font-medium cursor-pointer disabled:cursor-not-allowed disabled:opacity-50 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-brand"
        @click="emit('retry')"
      >
        <Icon icon="i-lucide-refresh-ccw" class="size-[14px] flex-shrink-0" />
        {{ t('RICH_MESSAGE.FAILURE.RETRY') }}
      </button>
      <router-link
        v-if="mostraCanal"
        :to="telaDoCanal"
        class="inline-flex items-center gap-1.5 min-h-11 px-3 rounded-lg font-medium focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-brand"
        :class="
          pedeReconexao
            ? 'bg-n-brand text-white'
            : 'bg-n-alpha-2 text-n-slate-12'
        "
      >
        <Icon icon="i-lucide-plug" class="size-[14px] flex-shrink-0" />
        {{
          pedeReconexao
            ? t('ERRO_DA_META.RECONEXAO.RECONECTAR')
            : t('ERRO_DA_META.RECONEXAO.VER_CANAL')
        }}
      </router-link>
    </div>
  </div>
</template>
