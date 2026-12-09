<script setup>
// A faixa do topo da página Ligações quando o resumo das ligações parou pela chave da
// OpenAI da conta (#3508): sem chave, chave recusada ou sem crédito. Um aviso só, não um
// por linha. Quem troca a chave tem o botão; os outros sabem a quem pedir.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import {
  TEXTOS_DA_CHAVE,
  destinoDaChave,
  nomeDeQuemAdministra,
} from 'dashboard/components-next/conversa-canal/ligacao/ligacao';

const props = defineProps({
  estado: { type: String, required: true },
});

// A raiz é `contents` (some sem v-if na raiz): a margem que a página passa vai para a faixa.
defineOptions({ inheritAttrs: false });

const VOLTAR = 'ligacoes';

const { t } = useI18n();
const router = useRouter();
const agentes = useMapGetter('agents/getAgents');
const resolveAChave = usePermissionGranted('integration_manage');

const textos = computed(() => TEXTOS_DA_CHAVE[props.estado]);

const quemAdministra = computed(
  () =>
    nomeDeQuemAdministra(agentes.value) ||
    t('LIGACAO_NO_PAINEL.GRAVACAO.QUEM_ADMINISTRA')
);

const titulo = computed(() => {
  if (resolveAChave.value) return t(textos.value.titulo);
  return props.estado === 'sem_chave'
    ? t('LIGACAO_NO_PAINEL.PAGINA.SEM_CHAVE_TITULO_ATENDENTE')
    : t('LIGACAO_NO_PAINEL.PAGINA.PARADO_TITULO_ATENDENTE');
});

const texto = computed(() => {
  if (resolveAChave.value) return t(textos.value.texto);
  const chave =
    props.estado === 'sem_chave'
      ? 'LIGACAO_NO_PAINEL.PAGINA.SEM_CHAVE_TEXTO_ATENDENTE'
      : 'LIGACAO_NO_PAINEL.PAGINA.PARADO_TEXTO_ATENDENTE';
  return t(chave, { nome: quemAdministra.value });
});

const irParaAChave = () => {
  const { link, rota } = destinoDaChave(props.estado, VOLTAR);
  if (link) window.open(link, '_blank', 'noopener');
  else router.push(rota);
};
</script>

<template>
  <!-- Raiz sempre presente (vue/no-root-v-if): o que some é o conteúdo. -->
  <div class="contents">
    <div
      v-if="textos"
      v-bind="$attrs"
      class="flex flex-wrap items-center gap-3 p-4 mt-4 rounded-xl bg-n-alpha-1 outline outline-1 outline-n-weak"
      role="status"
      data-faixa-do-resumo
    >
      <Icon
        :icon="resolveAChave ? textos.icone : 'i-lucide-key-round'"
        class="size-5 shrink-0 text-n-teal-11"
      />
      <div class="flex-1 min-w-[220px]">
        <p class="m-0 text-body-main font-medium text-n-slate-12">
          {{ titulo }}
        </p>
        <p class="m-0 text-body-main text-n-slate-11">{{ texto }}</p>
      </div>
      <Button
        v-if="resolveAChave"
        :label="t(textos.botao)"
        :icon="textos.iconeDoBotao"
        size="sm"
        class="!h-11"
        data-ir-para-a-chave
        @click="irParaAChave"
      />
    </div>
  </div>
</template>
