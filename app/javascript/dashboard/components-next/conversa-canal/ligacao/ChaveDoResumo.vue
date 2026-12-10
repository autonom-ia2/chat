<script setup>
// O resumo da ligação parou pela chave da OpenAI da conta (sem chave, chave recusada, sem crédito): quem pode resolver
// vê o que fazer e o botão; quem não pode, o nome de quem resolve. Vale para a gravação (#3508) e para o que a agente
// de IA disse sem gravação (#3606). Sem crédito, "Tentar agora" (a conta pôs crédito e não precisa esperar a próxima
// tentativa sozinha): quem usa pede pelo useResumoPedido e passa o andamento do pedido.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import { useMapGetter } from 'dashboard/composables/store';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import {
  TEXTOS_DA_CHAVE,
  destinoDaChave,
  nomeDeQuemAdministra,
} from './ligacao';

const props = defineProps({
  // sem_chave | chave_invalida | sem_credito
  resumo: { type: String, required: true },
  conversationId: { type: Number, default: null },
  pedindo: { type: Boolean, default: false },
  pedidoFalhou: { type: Boolean, default: false },
  // O servidor aceitou o "Tentar agora" e o crédito ainda não chegou: diz que tentou.
  tentou: { type: Boolean, default: false },
});
const emit = defineEmits(['tentar']);

const { t } = useI18n();
const router = useRouter();
// Quem troca a chave da conta: o administrador ou a função com integration_manage.
const resolveAChave = usePermissionGranted('integration_manage');
const agentes = useMapGetter('agents/getAgents');
const quemAdministra = computed(
  () =>
    nomeDeQuemAdministra(agentes.value) ||
    t('LIGACAO_NO_PAINEL.GRAVACAO.QUEM_ADMINISTRA')
);
const textos = computed(() => TEXTOS_DA_CHAVE[props.resumo]);

const irParaAChave = () => {
  const { link, rota } = destinoDaChave(props.resumo, props.conversationId);
  if (link) window.open(link, '_blank', 'noopener');
  else router.push(rota);
};
</script>

<template>
  <div
    v-if="resolveAChave"
    class="flex flex-col gap-3 p-3 rounded-lg bg-[#F0F2F5] dark:bg-white/[0.06]"
    data-chave-admin
  >
    <div class="flex items-start gap-2.5">
      <Icon
        :icon="textos.icone"
        class="size-5 shrink-0 text-[#008069] dark:text-[#21C063]"
      />
      <div class="min-w-0">
        <p
          class="m-0 font-medium text-[14px] leading-[20px] text-[#0A0A0A] dark:text-[#FAFAFA]"
        >
          {{ t(textos.titulo) }}
        </p>
        <p
          class="m-0 mt-0.5 text-[13px] leading-[18px] text-[#3B3B3B] dark:text-[#D1D1D1]"
        >
          {{ t(textos.texto) }}
        </p>
      </div>
    </div>
    <div class="flex flex-wrap gap-2 ms-[30px]">
      <Button
        :label="t(textos.botao)"
        :icon="textos.iconeDoBotao"
        size="sm"
        class="!h-11"
        data-ir-para-a-chave
        @click="irParaAChave"
      />
      <Button
        v-if="resumo === 'sem_credito'"
        :label="t('LIGACAO_NO_PAINEL.GRAVACAO.TENTAR_AGORA')"
        variant="outline"
        color="slate"
        size="sm"
        class="!h-11 !bg-n-solid-1 !text-n-slate-12"
        :is-loading="pedindo"
        data-tentar-agora
        @click="emit('tentar')"
      />
    </div>
    <p
      v-if="pedidoFalhou"
      class="m-0 ms-[30px] text-[13px] leading-[18px] text-[#3B3B3B] dark:text-[#D1D1D1]"
      role="status"
    >
      {{ t('LIGACAO_NO_PAINEL.GRAVACAO.TENTAR_FALHOU') }}
    </p>
    <p
      v-else-if="tentou && resumo === 'sem_credito'"
      class="m-0 ms-[30px] text-[13px] leading-[18px] text-[#3B3B3B] dark:text-[#D1D1D1]"
      role="status"
      data-ainda-sem-credito
    >
      {{ t('LIGACAO_NO_PAINEL.CONVERSA.AINDA_SEM_CREDITO') }}
    </p>
  </div>
  <p
    v-else
    class="m-0 flex items-start gap-1.5 text-[13px] leading-[18px] text-[#3B3B3B] dark:text-[#D1D1D1]"
    data-chave-atendente
  >
    <Icon
      icon="i-lucide-sparkles"
      class="size-4 shrink-0 mt-px text-[#8696A0]"
    />
    <span>
      {{
        resumo === 'sem_chave'
          ? t('LIGACAO_NO_PAINEL.GRAVACAO.ATENDENTE_SEM_CHAVE', {
              nome: quemAdministra,
            })
          : t('LIGACAO_NO_PAINEL.GRAVACAO.ATENDENTE_PROBLEMA', {
              nome: quemAdministra,
            })
      }}
    </span>
  </p>
</template>
