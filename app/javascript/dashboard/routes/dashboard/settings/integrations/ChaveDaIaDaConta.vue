<script setup>
// A chave da OpenAI da conta na própria página da integração (#3508), sem modal: o passo a
// passo da OpenAI fica à vista enquanto a pessoa cria a chave, e o campo fica ao lado (embaixo
// no celular). Quem chega de uma ligação (?voltar=<conversa>) ou da página Ligações
// (?voltar=ligacoes) volta para lá depois de salvar, e o resumo começa sozinho no servidor. Quem
// chega de outra tela do painel (?voltar=/app/accounts/..., #3530) também volta para ela.
// Com a chave já salva, o mesmo campo troca a chave (o que mais estava salvo vai junto) e, no
// celular, vem antes do passo a passo: quem veio trocar já tem a chave. Sem chave, "Já tenho a
// chave" leva direto ao campo. O sino da chave recusada chega com ?motivo=chave_invalida.
import { computed, ref, useTemplateRef } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { useAlert } from 'dashboard/composables';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { useIntegrationHook } from 'dashboard/composables/useIntegrationHook';
import {
  CRM_AI_INTEGRATION_ID,
  isCrmAiKeyPending,
} from 'dashboard/helper/crmAiKey';
import Input from 'dashboard/components-next/input/Input.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import OpenAiKeyGuide from './OpenAiKeyGuide.vue';
import { voltarDaChave } from './voltarDaChave';

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const store = useStore();
const { integration } = useIntegrationHook(CRM_AI_INTEGRATION_ID);
const conversaPeloNumero = useMapGetter('getConversationById');
const painel = useTemplateRef('painel');

const chave = ref('');
const salvando = ref(false);
const aviso = ref('');

const voltar = computed(() =>
  voltarDaChave(route.query.voltar, route.params.accountId)
);
const hook = computed(() => integration.value?.hooks?.[0] || null);

// O passo a passo aparece enquanto falta a chave e para quem veio trocá-la (ligação ou sino).
const mostrarPassos = computed(
  () =>
    isCrmAiKeyPending(integration.value) ||
    Boolean(voltar.value) ||
    route.query.chave === 'trocar'
);

// #4087: nos Primeiros passos, o "é aqui" ensina a pôr crédito e a criar a chave antes de mandar colar.
const COLAR = 'PASTE_HERE';
const vez = ref('BILLING');
const vezDeColar = computed(
  () => vez.value === COLAR || Boolean(hook.value) || !mostrarPassos.value
);
const aoAbrir = passo => {
  if (vez.value !== COLAR)
    vez.value = passo === 'BILLING' ? 'CREATE_KEY' : COLAR;
};

const recusada = computed(() => route.query.motivo === 'chave_invalida');

const faixa = computed(() => {
  if (!voltar.value) return '';
  if (voltar.value.tipo === 'ligacoes') {
    return t('LIGACAO_NO_PAINEL.CHAVE_DA_IA.VEIO_DAS_LIGACOES');
  }
  if (voltar.value.tipo === 'caminho') {
    // A linha "Ligações" do agente manda o nome dele (#3530): a pessoa reconhece de onde veio.
    const { nome } = route.query;
    return typeof nome === 'string' && nome
      ? t('LIGACAO_NO_PAINEL.CHAVE_DA_IA.VEIO_DAS_LIGACOES_DO_AGENTE', { nome })
      : t('LIGACAO_NO_PAINEL.CHAVE_DA_IA.VEIO_DE_OUTRA_TELA');
  }
  const nome = conversaPeloNumero.value(voltar.value.conversa)?.meta?.sender
    ?.name;
  return nome
    ? t('LIGACAO_NO_PAINEL.CHAVE_DA_IA.VEIO_DA_LIGACAO', { nome })
    : t('LIGACAO_NO_PAINEL.CHAVE_DA_IA.VEIO_DE_UMA_LIGACAO');
});

const rotuloDoBotao = computed(() => {
  if (voltar.value?.tipo === 'ligacoes') {
    return t('LIGACAO_NO_PAINEL.CHAVE_DA_IA.SALVAR_E_VOLTAR_LIGACOES');
  }
  if (voltar.value?.tipo === 'caminho') {
    return t('LIGACAO_NO_PAINEL.CHAVE_DA_IA.SALVAR_E_VOLTAR_DE_ONDE_VEIO');
  }
  if (voltar.value) return t('LIGACAO_NO_PAINEL.CHAVE_DA_IA.SALVAR_E_VOLTAR');
  return t('LIGACAO_NO_PAINEL.CHAVE_DA_IA.SALVAR');
});

const salvar = async () => {
  const novaChave = chave.value.trim();
  if (!novaChave) return;
  salvando.value = true;
  aviso.value = '';
  try {
    if (hook.value) {
      // Só a chave muda: o endereço da OpenAI já salvo (api_base) e o "ligado" vão junto.
      await store.dispatch('integrations/updateHook', {
        hookId: hook.value.id,
        status: 'enabled',
        settings: { ...hook.value.settings, api_key: novaChave, enabled: true },
      });
    } else {
      await store.dispatch('integrations/createHook', {
        app_id: CRM_AI_INTEGRATION_ID,
        settings: { api_key: novaChave },
      });
    }
    chave.value = '';
    useAlert(t('LIGACAO_NO_PAINEL.CHAVE_DA_IA.SALVA'));
    // #4086: quem está conversando por voz com o Guia ouve dele o resultado.
    emitter.emit(BUS_EVENTS.GUIDE_SEGREDO_CONFERIDO, { certo: true });
    if (voltar.value) router.push(voltar.value.rota);
  } catch (erro) {
    const recusou = erro?.response?.status === 422;
    aviso.value = recusou
      ? t('LIGACAO_NO_PAINEL.CHAVE_DA_IA.RECUSADA')
      : t('LIGACAO_NO_PAINEL.CHAVE_DA_IA.NAO_SALVOU');
    if (recusou)
      emitter.emit(BUS_EVENTS.GUIDE_SEGREDO_CONFERIDO, { certo: false });
  } finally {
    salvando.value = false;
  }
};

// A saída da faixa, com ou sem chave salva: sem o "‹ Integrações" no cabeçalho (#3530), é ela que leva de volta. "Sem
// trocar a chave" só com a IA ligada; a chave recusada ou desligada (o registro fica) ainda é "Voltar sem ativar".
const voltarSemAtivar = () => router.push(voltar.value.rota);

// O "Conectar" do cartão da integração traz a pessoa para o campo, em vez de abrir um modal.
const focar = () => {
  vez.value = COLAR;
  painel.value?.scrollIntoView?.({ block: 'nearest', behavior: 'smooth' });
  painel.value?.querySelector('input')?.focus();
};
defineExpose({ focar });
</script>

<template>
  <div class="flex flex-col gap-4">
    <div
      v-if="recusada"
      class="flex flex-wrap items-center gap-x-3 gap-y-1 px-4 py-2 rounded-xl bg-n-amber-2 outline outline-1 outline-n-amber-5"
      role="status"
      data-chave-recusada
    >
      <Icon icon="i-lucide-key-round" class="size-5 shrink-0 text-n-amber-11" />
      <p class="flex-1 min-w-[220px] m-0 py-2 text-body-main text-n-slate-12">
        {{ t('LIGACAO_NO_PAINEL.CHAVE_DA_IA.MOTIVO_RECUSADA') }}
      </p>
    </div>

    <Button
      v-if="mostrarPassos && !hook"
      :label="t('LIGACAO_NO_PAINEL.CHAVE_DA_IA.JA_TENHO_A_CHAVE')"
      icon="i-lucide-arrow-down"
      variant="outline"
      class="!h-11 w-full lg:!hidden"
      data-ja-tenho-a-chave
      @click="focar"
    />

    <div
      v-if="faixa"
      class="flex flex-wrap items-center gap-x-3 gap-y-1 px-4 py-2 rounded-xl bg-n-teal-2 outline outline-1 outline-n-teal-5"
      data-veio-da-ligacao
    >
      <Icon
        icon="i-lucide-corner-up-left"
        class="size-5 shrink-0 text-n-teal-11"
      />
      <p class="flex-1 min-w-[220px] m-0 py-2 text-body-main text-n-slate-12">
        {{ faixa }}
      </p>
      <button
        type="button"
        class="min-h-11 px-0 bg-transparent text-body-main font-medium text-n-blue-11"
        data-voltar-sem-ativar
        @click="voltarSemAtivar"
      >
        {{
          hook && !isCrmAiKeyPending(integration)
            ? t('LIGACAO_NO_PAINEL.CHAVE_DA_IA.VOLTAR_SEM_TROCAR')
            : t('LIGACAO_NO_PAINEL.CHAVE_DA_IA.VOLTAR_SEM_ATIVAR')
        }}
      </button>
    </div>

    <div
      class="grid gap-4 items-start"
      :class="
        mostrarPassos ? 'lg:grid-cols-[minmax(0,1fr)_380px] lg:gap-6' : ''
      "
    >
      <OpenAiKeyGuide
        v-if="mostrarPassos"
        :guia-abre="vezDeColar ? undefined : 'integration-ai-key'"
        :vez="vez"
        @abriu="aoAbrir"
      />

      <section
        ref="painel"
        class="flex flex-col gap-4 p-6 rounded-xl bg-n-card outline outline-1 outline-n-container lg:sticky lg:top-6"
        :class="{ 'order-first lg:order-none': hook }"
        data-chave-da-ia
        :data-guia="vezDeColar ? 'integration-ai-key' : undefined"
        @focusin="vez = COLAR"
      >
        <div class="flex flex-col gap-1">
          <h3 class="m-0 text-heading-2 text-n-slate-12">
            {{
              hook
                ? t('LIGACAO_NO_PAINEL.CHAVE_DA_IA.TROCAR_TITULO')
                : t('LIGACAO_NO_PAINEL.CHAVE_DA_IA.COLE_AQUI')
            }}
          </h3>
          <p class="m-0 text-body-main text-n-slate-11">
            {{
              mostrarPassos && !hook
                ? t('LIGACAO_NO_PAINEL.CHAVE_DA_IA.PASSO')
                : t('LIGACAO_NO_PAINEL.CHAVE_DA_IA.SUBSTITUI')
            }}
          </p>
        </div>
        <Input
          v-model="chave"
          type="password"
          autocomplete="off"
          :label="t('LIGACAO_NO_PAINEL.CHAVE_DA_IA.CAMPO')"
          :placeholder="t('LIGACAO_NO_PAINEL.CHAVE_DA_IA.EXEMPLO')"
          custom-input-class="!h-11"
          :message="aviso"
          :message-type="aviso ? 'error' : 'info'"
          wrap-message
          @enter="salvar"
        />
        <Button
          :label="rotuloDoBotao"
          icon="i-lucide-check"
          class="!h-11 w-full"
          :disabled="!chave.trim()"
          :is-loading="salvando"
          data-salvar-chave
          @click="salvar"
        />
      </section>
    </div>
  </div>
</template>
