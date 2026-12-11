<script setup>
// #3669 (telas 20, 28 e 29) — as ligações do WhatsApp oficial (Calling da Meta) no desenho da tela nova do canal. Mesma
// lógica do WhatsappCallingPage: uma chave pede à Meta; enquanto ela responde, a chave fica travada e a tela diz que está
// pedindo; se a Meta recusar, diz o motivo dela e o que fazer. O servidor não guarda a recusa (#3761):
// o motivo aparece só nesta visita.
import { computed, ref, toRef, watch } from 'vue';
import { useStore } from 'vuex';
import { useI18n } from 'vue-i18n';
import InboxesAPI from 'dashboard/api/inboxes';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import AvisoDaJornada from '../../canais/conectar/AvisoDaJornada.vue';
import BotaoDaJornada from '../../canais/conectar/BotaoDaJornada.vue';
import PedirAjudaAEquipe from '../../canais/conectar/PedirAjudaAEquipe.vue';
import CartaoDaParte from '../../canal/partes/CartaoDaParte.vue';
import ChaveDaParte from '../../canal/partes/ChaveDaParte.vue';
import {
  useCallSettingsForm,
  sharedSavedValues,
  sharedSteps,
} from './useCallSettingsForm';

const props = defineProps({
  inbox: { type: Object, default: () => ({}) },
});

const store = useStore();
const { t } = useI18n();
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tl = chave => t(`CANAL_LIGACOES.${chave}`);
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const label = chave => t(`INBOX_MGMT.CALL_SETTINGS.${chave}`);

const savedValues = () => ({
  ...sharedSavedValues(props.inbox),
  permissionRequestBody:
    props.inbox.provider_config?.call_permission_request_body || '',
});
const buildSteps = (changed, values) => {
  const { id } = props.inbox;
  const steps = [];
  if (changed(['permissionRequestBody'])) {
    steps.push(() =>
      store.dispatch('inboxes/updateInbox', {
        id,
        formData: false,
        channel: {
          provider_config: {
            ...props.inbox.provider_config,
            call_permission_request_body:
              values.permissionRequestBody.trim() || null,
          },
        },
      })
    );
  }
  return [...steps, ...sharedSteps(id, changed, values)];
};
const { form, isSaving, isDirty, save } = useCallSettingsForm(
  toRef(props, 'inbox'),
  savedValues,
  buildSteps
);

const ligadas = ref(!!props.inbox.provider_config?.calling_enabled);
watch(
  () => props.inbox.provider_config?.calling_enabled,
  valor => {
    ligadas.value = !!valor;
  }
);

// '' | 'pedindo' | 'desligando'
const mudando = ref('');
// A recusa da Meta nesta visita: { motivo } (motivo vazio quando ela não disse).
const recusa = ref(null);
const naoDesligou = ref(false);

const pedir = async () => {
  if (mudando.value) return;
  recusa.value = null;
  mudando.value = 'pedindo';
  try {
    await InboxesAPI.enableWhatsappCalling(props.inbox.id);
    ligadas.value = true;
    await store.dispatch('inboxes/getItem', props.inbox.id).catch(() => {});
  } catch (erro) {
    const motivo = parseAPIErrorResponse(erro);
    recusa.value = { motivo: typeof motivo === 'string' ? motivo : '' };
  } finally {
    mudando.value = '';
  }
};

const desligar = async () => {
  if (mudando.value) return;
  naoDesligou.value = false;
  mudando.value = 'desligando';
  try {
    await InboxesAPI.disableWhatsappCalling(props.inbox.id);
    ligadas.value = false;
    await store.dispatch('inboxes/getItem', props.inbox.id).catch(() => {});
  } catch (_) {
    naoDesligou.value = true;
  } finally {
    mudando.value = '';
  }
};

const mudarChave = valor => (valor ? pedir() : desligar());
// Pedindo, a chave mostra ligada: é o que a pessoa pediu.
const chaveLigada = computed(
  () => ligadas.value || mudando.value === 'pedindo'
);

// Escrever depende de gravar: sem gravação, não há o que escrever.
const mudarGravar = valor => {
  form.value.recordingEnabled = valor;
  if (!valor) form.value.transcriptionEnabled = false;
};
</script>

<template>
  <div data-ligacoes-meta class="flex flex-col gap-4">
    <section
      class="flex flex-col gap-5 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6 sm:p-6"
    >
      <header class="flex items-start justify-between gap-4">
        <div class="flex flex-col gap-1">
          <h3
            id="meta-ligacoes-titulo"
            class="m-0 text-lg font-semibold text-n-slate-12"
          >
            {{ tl('RECEBER_TITULO') }}
          </h3>
          <p id="meta-ligacoes-apoio" class="m-0 text-sm text-n-slate-11">
            {{ tl('RECEBER_APOIO') }}
          </p>
        </div>
        <ChaveDaParte
          data-chave-meta
          :ligada="chaveLigada"
          rotulo-id="meta-ligacoes-titulo"
          texto-id="meta-ligacoes-apoio"
          :travada="Boolean(mudando)"
          @update:ligada="mudarChave"
        />
      </header>

      <AvisoDaJornada
        v-if="mudando === 'pedindo'"
        data-meta-pedindo
        tom="azul"
        girando
        :titulo="tl('PEDINDO_TITULO')"
        :texto="tl('PEDINDO_TEXTO')"
      />
      <AvisoDaJornada
        v-else-if="recusa"
        data-meta-recusou
        tom="ambar"
        alerta
        :titulo="tl('RECUSOU_TITULO')"
        :texto="
          recusa.motivo
            ? t('CANAL_LIGACOES.RECUSOU_MOTIVO', { motivo: recusa.motivo })
            : tl('RECUSOU_SEM_MOTIVO')
        "
      >
        <p class="m-0 text-sm text-n-slate-12">{{ tl('RECUSOU_PROXIMO') }}</p>
        <template #acoes>
          <BotaoDaJornada
            data-pedir-de-novo
            icone="i-lucide-refresh-cw"
            :rotulo="tl('PEDIR_DE_NOVO')"
            @click="pedir"
          />
          <PedirAjudaAEquipe
            motivo="META_RECUSOU"
            prefixo="CANAL_LIGACOES.AJUDA"
            :caixa="inbox"
            oficial
            discreto
          />
        </template>
      </AvisoDaJornada>
      <AvisoDaJornada
        v-else-if="!ligadas"
        data-meta-info
        tom="azul"
        icone="i-lucide-info"
        :titulo="tl('META_INFO_TITULO')"
        :texto="tl('META_INFO_TEXTO')"
      />
      <template v-else>
        <AvisoDaJornada
          v-if="form.inboundCallsEnabled"
          data-meta-pronto
          tom="verde"
          :titulo="tl('PRONTO_TITULO')"
          :texto="tl('PRONTO_TEXTO')"
        />
        <AvisoDaJornada
          v-else
          data-meta-pausadas
          tom="azul"
          icone="i-lucide-circle-pause"
          :titulo="tl('PAUSADAS_TITULO')"
          :texto="tl('PAUSADAS_TEXTO')"
        />
        <div
          class="flex items-start justify-between gap-4 pt-4 border-t border-n-weak"
        >
          <div class="flex flex-col gap-1">
            <span
              id="meta-chegam-titulo"
              class="text-base font-semibold text-n-slate-12"
            >
              {{ tl('CHEGAM') }}
            </span>
            <span id="meta-chegam-texto" class="text-sm text-n-slate-11">
              {{ tl('CHEGAM_TEXTO') }}
            </span>
          </div>
          <ChaveDaParte
            data-chave-chegam
            :ligada="form.inboundCallsEnabled"
            rotulo-id="meta-chegam-titulo"
            texto-id="meta-chegam-texto"
            :travada="isSaving"
            @update:ligada="valor => (form.inboundCallsEnabled = valor)"
          />
        </div>
      </template>
      <p
        v-if="naoDesligou"
        role="alert"
        class="m-0 text-sm font-semibold text-n-ruby-11"
      >
        {{ tl('DESLIGAR_NAO_DEU') }}
      </p>
    </section>

    <CartaoDaParte data-meta-depois :titulo="tl('DEPOIS_TITULO')">
      <div class="flex flex-col divide-y divide-n-weak">
        <div class="flex items-start justify-between gap-4 pb-4">
          <div class="flex flex-col gap-1">
            <span
              id="meta-gravar-titulo"
              class="text-base font-semibold text-n-slate-12"
            >
              {{ tl('GRAVAR') }}
            </span>
            <span id="meta-gravar-texto" class="text-sm text-n-slate-11">
              {{ tl('GRAVAR_TEXTO') }}
            </span>
          </div>
          <ChaveDaParte
            data-chave-gravar
            :ligada="ligadas && form.recordingEnabled"
            rotulo-id="meta-gravar-titulo"
            texto-id="meta-gravar-texto"
            :travada="!ligadas || isSaving"
            @update:ligada="mudarGravar"
          />
        </div>
        <div class="flex items-start justify-between gap-4 pt-4">
          <div class="flex flex-col gap-1">
            <span
              id="meta-escrever-titulo"
              class="text-base font-semibold text-n-slate-12"
            >
              {{ tl('ESCREVER') }}
            </span>
            <span id="meta-escrever-texto" class="text-sm text-n-slate-11">
              {{ tl('ESCREVER_TEXTO') }}
            </span>
          </div>
          <ChaveDaParte
            data-chave-escrever
            :ligada="ligadas && form.transcriptionEnabled"
            rotulo-id="meta-escrever-titulo"
            texto-id="meta-escrever-texto"
            :travada="!ligadas || !form.recordingEnabled || isSaving"
            @update:ligada="valor => (form.transcriptionEnabled = valor)"
          />
        </div>
      </div>
      <p v-if="!ligadas" class="m-0 text-sm text-n-slate-11">
        {{ tl('DEPOIS_INDISPONIVEL') }}
      </p>
    </CartaoDaParte>

    <CartaoDaParte
      v-if="ligadas"
      data-meta-permissao
      :titulo="tl('PEDIR_PERMISSAO_TITULO')"
      :apoio="label('CALLING_CUSTOMERS.DESCRIPTION')"
    >
      <div class="flex flex-col gap-1.5">
        <label
          :for="`meta-permissao-${inbox.id}`"
          class="mb-0 text-sm font-semibold text-n-slate-12"
        >
          {{ label('CALLING_CUSTOMERS.PERMISSION_MESSAGE') }}
        </label>
        <TextArea
          :id="`meta-permissao-${inbox.id}`"
          v-model="form.permissionRequestBody"
          :placeholder="label('CALLING_CUSTOMERS.PERMISSION_PLACEHOLDER')"
          auto-height
        />
        <p class="m-0 text-sm text-n-slate-11">
          {{ label('CALLING_CUSTOMERS.PERMISSION_HELP') }}
        </p>
      </div>
    </CartaoDaParte>

    <div
      v-if="ligadas && isDirty"
      class="sticky bottom-0 flex justify-end py-3 bg-n-background"
    >
      <BotaoDaJornada
        data-meta-salvar
        :rotulo="label('SAVE')"
        :carregando="isSaving"
        @click="save"
      />
    </div>
  </div>
</template>
