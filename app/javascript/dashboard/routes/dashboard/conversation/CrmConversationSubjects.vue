<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAoFicar } from 'dashboard/composables/useAoFicar';
import NextButton from 'dashboard/components-next/button/Button.vue';
import CrmKanbanAPI from 'dashboard/api/crmKanban';
import {
  CLOSED_STATUSES,
  cardStatusLabel,
} from 'dashboard/routes/dashboard/crm/helpers/cardOutcome';
import { lerAssuntosDaConversa } from 'dashboard/routes/dashboard/crm/composables/lerAssuntosDaConversa';
import {
  crmSubjectsChange,
  notifyCrmSubjectsChanged,
} from 'dashboard/routes/dashboard/crm/composables/useCrmConversationStages';
import CrmNewSubjectDialog from './CrmNewSubjectDialog.vue';

// Assuntos da conversa (#1143): cada card dela numa linha, o assunto atual marcado. Clicar num assunto aberto faz
// dele o atual; "Novo assunto" abre o diálogo. Sem permissão de editar cards, a lista só informa. Multifunil 5b: no
// modo Sugerir, a sugestão da IA aparece em cima da lista, com aceitar e Ignorar.
const props = defineProps({
  conversationId: { type: [Number, String], required: true },
  canManage: { type: Boolean, default: false },
});

const STAGE_FALLBACK_COLOR = '#64748b';

const { t } = useI18n();

const subjects = ref([]);
const isLoading = ref(false);
const hasError = ref(false);
const switchingId = ref(null);
const dialogRef = ref(null);
const suggestion = ref(null);
const answering = ref(false);

const hasSubjects = computed(() => subjects.value.length > 0);

// Troca rápida de conversa: só a resposta da conversa aberta agora vale.
let lastRequest = 0;
const fetchSubjects = async () => {
  if (!props.conversationId) return;
  lastRequest += 1;
  const requestId = lastRequest;
  const requestedFor = props.conversationId;
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await lerAssuntosDaConversa(requestedFor);
    if (requestId !== lastRequest) return;
    subjects.value = data?.payload || [];
    suggestion.value = data?.suggestion || null;
  } catch {
    if (requestId === lastRequest) hasError.value = true;
  } finally {
    if (requestId === lastRequest) isLoading.value = false;
  }
};

const afterChange = () => notifyCrmSubjectsChanged(props.conversationId);

const canSwitch = subject =>
  props.canManage &&
  subject.status === 'open' &&
  !subject.current &&
  !switchingId.value;

const makeCurrent = async subject => {
  if (!canSwitch(subject)) return;
  switchingId.value = subject.id;
  try {
    await CrmKanbanAPI.focusConversationSubject(
      props.conversationId,
      subject.id
    );
    useAlert(
      t('CRM_KANBAN.CONVERSATION.SUBJECTS.SWITCHED', { title: subject.title })
    );
    await afterChange();
  } catch {
    useAlert(t('CRM_KANBAN.CONVERSATION.SUBJECTS.SWITCH_ERROR'));
  } finally {
    switchingId.value = null;
  }
};

const statusLabel = subject => {
  if (!CLOSED_STATUSES.includes(subject.status)) return '';
  return cardStatusLabel(t, subject.status, {
    metadata: { outcome_labels: subject.outcome_labels },
  });
};

const openNewSubject = () => dialogRef.value?.open();

// #2162: a sugestão que veio de uma dúvida da IA pergunta "criar card?"; pode vir sem nome (o card nasce sem nome).
const doubtCreateTexts = params => [
  params.title
    ? t(
        'CRM_KANBAN.CONVERSATION.SUBJECTS.SUGGESTION_DOUBT_CREATE_TITLE',
        params
      )
    : t('CRM_KANBAN.CONVERSATION.SUBJECTS.SUGGESTION_DOUBT_CREATE', params),
  t('CRM_KANBAN.CONVERSATION.SUBJECTS.SUGGESTION_DOUBT_CREATE_ACCEPT'),
];

const suggestionTexts = () => {
  const params = {
    title: suggestion.value.title || suggestion.value.card_title,
    pipeline: suggestion.value.pipeline_name,
  };
  return {
    create: suggestion.value.duvida
      ? doubtCreateTexts(params)
      : [
          t('CRM_KANBAN.CONVERSATION.SUBJECTS.SUGGESTION_CREATE', params),
          t('CRM_KANBAN.CONVERSATION.SUBJECTS.SUGGESTION_CREATE_ACCEPT'),
        ],
    rename: [
      t('CRM_KANBAN.CONVERSATION.SUBJECTS.SUGGESTION_RENAME', params),
      t('CRM_KANBAN.CONVERSATION.SUBJECTS.SUGGESTION_RENAME_ACCEPT'),
    ],
    focus: [
      t('CRM_KANBAN.CONVERSATION.SUBJECTS.SUGGESTION_FOCUS', params),
      t('CRM_KANBAN.CONVERSATION.SUBJECTS.SUGGESTION_FOCUS_ACCEPT'),
    ],
  };
};

// [texto, rótulo do botão de aceitar]; nada para mostrar sem sugestão ou com ação desconhecida.
const suggestionView = computed(() => {
  if (!suggestion.value || !props.canManage) return null;
  const [text, accept] = suggestionTexts()[suggestion.value.action] || [];
  return text ? { text, accept } : null;
});

const answerSuggestion = async accept => {
  if (!suggestion.value || answering.value) return;
  answering.value = true;
  const { id } = suggestion.value;
  const answeredFor = props.conversationId;
  try {
    if (accept) {
      await CrmKanbanAPI.acceptSubjectSuggestion(props.conversationId, id);
    } else {
      await CrmKanbanAPI.dismissSubjectSuggestion(props.conversationId, id);
    }
    if (answeredFor === props.conversationId) suggestion.value = null;
  } catch {
    useAlert(t('CRM_KANBAN.CONVERSATION.SUBJECTS.SUGGESTION_ERROR'));
  } finally {
    answering.value = false;
    await afterChange();
  }
};

watch(
  () => crmSubjectsChange.value,
  change => {
    if (String(change.conversationId) === String(props.conversationId)) {
      fetchSubjects();
    }
  }
);

const aoFicar = useAoFicar();
watch(
  () => props.conversationId,
  () => {
    // A resposta da conversa de antes não vale mais, mesmo que o pedido desta ainda espere.
    lastRequest += 1;
    subjects.value = [];
    suggestion.value = null;
    hasError.value = false;
    isLoading.value = Boolean(props.conversationId);
    aoFicar(fetchSubjects);
  },
  { immediate: true }
);
</script>

<template>
  <!-- grid-cols-1 = minmax(0, 1fr): a coluna não cresce com o texto, e o bloco cabe na coluna da conversa. -->
  <div class="grid min-w-0 grid-cols-1 gap-2" data-crm-conversation-subjects>
    <div class="flex min-w-0 items-center justify-between gap-2">
      <span class="min-w-0 truncate text-xs font-medium text-n-slate-11">
        {{ t('CRM_KANBAN.CONVERSATION.SUBJECTS.LABEL') }}
      </span>
      <NextButton
        v-if="canManage"
        :label="t('CRM_KANBAN.CONVERSATION.SUBJECTS.NEW')"
        icon="i-lucide-plus"
        xs
        slate
        faded
        class="shrink-0"
        @click="openNewSubject"
      />
    </div>

    <div
      v-if="suggestionView"
      class="grid grid-cols-1 gap-2 rounded-lg border border-n-amber-6 bg-n-amber-2 px-2.5 py-2"
      data-crm-subject-suggestion
    >
      <p
        class="mb-0 flex items-start gap-1.5 text-sm leading-5 text-n-slate-12"
        role="status"
      >
        <span
          class="i-lucide-sparkles mt-0.5 size-4 shrink-0 text-n-amber-11"
        />
        <span class="min-w-0 break-words">{{ suggestionView.text }}</span>
      </p>
      <div class="flex flex-wrap gap-2">
        <NextButton
          :label="suggestionView.accept"
          xs
          :is-loading="answering"
          :disabled="answering"
          data-crm-subject-suggestion-accept
          @click="answerSuggestion(true)"
        />
        <NextButton
          :label="t('CRM_KANBAN.CONVERSATION.SUBJECTS.SUGGESTION_DISMISS')"
          xs
          slate
          faded
          :disabled="answering"
          data-crm-subject-suggestion-dismiss
          @click="answerSuggestion(false)"
        />
      </div>
    </div>

    <p
      v-if="isLoading && !hasSubjects"
      class="mb-0 text-xs leading-5 text-n-slate-11"
    >
      {{ t('CRM_KANBAN.CONVERSATION.SUBJECTS.LOADING') }}
    </p>
    <div
      v-else-if="hasError"
      class="flex items-center justify-between gap-2 text-xs leading-5 text-n-slate-11"
    >
      <span class="min-w-0">
        {{ t('CRM_KANBAN.CONVERSATION.SUBJECTS.LOAD_ERROR') }}
      </span>
      <NextButton
        :label="t('CRM_KANBAN.CONVERSATION.SUBJECTS.RETRY')"
        xs
        link
        @click="fetchSubjects"
      />
    </div>
    <p v-else-if="!hasSubjects" class="mb-0 text-xs leading-5 text-n-slate-11">
      {{
        canManage
          ? t('CRM_KANBAN.CONVERSATION.SUBJECTS.EMPTY')
          : t('CRM_KANBAN.CONVERSATION.STAGE_BADGE_EMPTY')
      }}
    </p>

    <ul v-else class="mb-0 grid min-w-0 list-none grid-cols-1 gap-1.5 p-0">
      <li v-for="subject in subjects" :key="subject.id" class="min-w-0">
        <component
          :is="canSwitch(subject) ? 'button' : 'div'"
          :type="canSwitch(subject) ? 'button' : undefined"
          class="flex min-h-11 w-full items-start gap-2 rounded-lg border px-2.5 py-2 text-start transition focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
          :class="[
            subject.current
              ? 'border-n-blue-7 bg-n-blue-2'
              : 'border-n-weak bg-n-alpha-black2',
            canSwitch(subject) ? 'hover:border-n-strong' : '',
            subject.status === 'open' ? '' : 'opacity-70',
          ]"
          :aria-current="subject.current ? 'true' : undefined"
          data-crm-subject
          @click="makeCurrent(subject)"
        >
          <span
            class="mt-1.5 size-2.5 shrink-0 rounded-full ring-1 ring-inset ring-n-strong"
            :style="{
              backgroundColor: subject.stage_color || STAGE_FALLBACK_COLOR,
            }"
          />
          <span class="flex min-w-0 flex-1 flex-col">
            <span
              class="truncate text-sm font-medium leading-5 text-n-slate-12"
            >
              {{ subject.title }}
            </span>
            <span class="truncate text-xs leading-5 text-n-slate-11">
              {{
                t('CRM_KANBAN.CONVERSATION.SUBJECTS.PIPELINE_STAGE', {
                  pipeline: subject.pipeline_name,
                  stage: subject.stage_name,
                })
              }}
            </span>
            <span
              v-if="subject.owner"
              class="truncate text-xs leading-5 text-n-slate-11"
            >
              {{ subject.owner.name }}
            </span>
            <span v-if="canSwitch(subject)" class="sr-only">
              {{ t('CRM_KANBAN.CONVERSATION.SUBJECTS.MAKE_CURRENT_HINT') }}
            </span>
          </span>
          <span
            v-if="subject.current"
            class="shrink-0 rounded-full bg-n-brand px-2 py-0.5 text-[11px] font-semibold leading-4 text-white"
          >
            {{ t('CRM_KANBAN.CONVERSATION.SUBJECTS.CURRENT') }}
          </span>
          <span
            v-else-if="statusLabel(subject)"
            class="shrink-0 rounded-full bg-n-alpha-2 px-2 py-0.5 text-[11px] font-semibold leading-4 text-n-slate-11"
          >
            {{ statusLabel(subject) }}
          </span>
        </component>
      </li>
    </ul>

    <CrmNewSubjectDialog
      ref="dialogRef"
      :conversation-id="conversationId"
      @created="afterChange"
    />
  </div>
</template>
