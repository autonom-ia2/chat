import { ref, computed, watch, nextTick } from 'vue';
import { useStore } from 'vuex';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import InboxesAPI from 'dashboard/api/inboxes';

// The form behind a Calls tab, Twilio or WhatsApp. `savedValues` reads the inbox's saved settings,
// and `buildSteps(changed, values)` returns the requests for the groups that changed. Steps run one
// at a time, since each write merges into the same provider_config; the inbox is refetched after.
// When a step fails, the edits are kept: the groups saved before it now match the refetched inbox,
// and the rest stay unsaved for another try.
export const useCallSettingsForm = (inbox, savedValues, buildSteps) => {
  const store = useStore();
  const { t } = useI18n();
  const form = ref(savedValues());
  const isSaving = ref(false);

  watch(
    () => [inbox.value.id, JSON.stringify(savedValues())],
    () => {
      form.value = savedValues();
    }
  );

  const changed = keys => {
    const current = savedValues();
    return keys.some(key => form.value[key] !== current[key]);
  };
  const isDirty = computed(() => changed(Object.keys(form.value)));

  // `semAviso`: quem chamou mostra o resultado na própria tela (#3669). `semAvisoDeSucesso`: quem chamou diz o sucesso
  // (#3759), e o erro continua aparecendo. `so`: grava só esses campos. Devolve se salvou.
  const save = async ({
    semAviso = false,
    semAvisoDeSucesso = false,
    so = null,
  } = {}) => {
    if (isSaving.value) return false;
    const mudou = so
      ? keys => changed(keys.filter(key => so.includes(key)))
      : changed;
    isSaving.value = true;
    const values = { ...form.value };
    let failed = false;
    try {
      await buildSteps(mudou, form.value).reduce(
        (previous, step) => previous.then(step),
        Promise.resolve()
      );
      if (!semAviso && !semAvisoDeSucesso)
        useAlert(t('INBOX_MGMT.EDIT.API.SUCCESS_MESSAGE'));
    } catch (error) {
      failed = true;
      const { data } = error?.response || {};
      if (!semAviso) {
        useAlert(
          data?.message || data?.error || t('INBOX_MGMT.EDIT.API.ERROR_MESSAGE')
        );
      }
    } finally {
      await store.dispatch('inboxes/getItem', inbox.value.id).catch(() => {});
      // Let the refetch reset the form first, then put the edits back
      await nextTick();
      if (failed) form.value = values;
      isSaving.value = false;
    }
    return !failed;
  };

  return { form, isSaving, isDirty, changed, save };
};

export const ROUTING_KEYS = [
  'ringStrategy',
  'ringStepSeconds',
  'assigneeRingsFirst',
  'callCooldownSeconds',
  'businessHoursCallsEnabled',
];

// The settings both providers save the same way
export const sharedSavedValues = inbox => ({
  inboundCallsEnabled: inbox.inbound_calls_enabled !== false,
  ringStrategy: inbox.ring_strategy,
  ringStepSeconds: inbox.ring_step_seconds,
  assigneeRingsFirst: inbox.assignee_rings_first !== false,
  businessHoursCallsEnabled: !!inbox.business_hours_calls_enabled,
  callCooldownSeconds: inbox.call_cooldown_seconds,
  recordingEnabled: inbox.recording_enabled !== false,
  transcriptionEnabled: inbox.transcription_enabled !== false,
});

export const sharedSteps = (id, changed, values) => {
  const steps = [];
  if (changed(['inboundCallsEnabled'])) {
    steps.push(() =>
      InboxesAPI.setInboundCalls(id, values.inboundCallsEnabled)
    );
  }
  if (changed(ROUTING_KEYS)) {
    steps.push(() => InboxesAPI.setCallRouting(id, values));
  }
  if (changed(['recordingEnabled', 'transcriptionEnabled'])) {
    steps.push(() => InboxesAPI.setCallRecording(id, values));
  }
  return steps;
};
