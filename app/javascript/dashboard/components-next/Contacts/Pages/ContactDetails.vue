<script setup>
import RecordReadOnly from 'dashboard/components-next/Relationships/RecordReadOnly.vue';
import { computed, ref, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { dynamicTime } from 'shared/helpers/timeHelper';
import { useExactTimestamp } from 'shared/composables/useExactTimestamp';

import RelationshipFields from 'dashboard/components-next/Relationships/RelationshipFields.vue';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import { nomeDoContatoNaTela } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import Button from 'dashboard/components-next/button/Button.vue';
import ContactLabels from 'dashboard/components-next/Contacts/ContactLabels/ContactLabels.vue';
import ContactsForm from 'dashboard/components-next/Contacts/ContactsForm/ContactsForm.vue';
import ConfirmContactDeleteDialog from 'dashboard/components-next/Contacts/ContactsForm/ConfirmContactDeleteDialog.vue';
import ContactOptOutSection from 'dashboard/components-next/Contacts/ContactOptOut/ContactOptOutSection.vue';
import ContactCustomerSection from 'dashboard/components-next/Contacts/ContactCustomer/ContactCustomerSection.vue';
import SecaoDaRelacao from 'dashboard/components-next/contato-relacao/SecaoDaRelacao.vue';
import { useRelacaoLigada } from 'dashboard/components-next/contato-relacao/useRelacaoLigada';
import { primeiroNomeDoContato } from 'dashboard/components-next/contato-relacao/primeiroNome';
import Policy from 'dashboard/components/policy.vue';

const props = defineProps({
  readOnly: { type: Boolean, default: false },
  selectedContact: {
    type: Object,
    required: true,
  },
});

const emit = defineEmits(['goToContactsList']);

const exactTimestamp = useExactTimestamp();
const relacaoLigada = useRelacaoLigada();

const { t, locale } = useI18n();
const store = useStore();

const confirmDeleteContactDialogRef = ref(null);

const avatarFile = ref(null);
const avatarUrl = ref('');

const contactsFormRef = ref(null);

const uiFlags = useMapGetter('contacts/getUIFlags');
const isUpdating = computed(() => uiFlags.value.isUpdating);

const isFormInvalid = computed(() => contactsFormRef.value?.isFormInvalid);

const contactData = ref({});
const readOnlyRows = computed(() => [
  {
    key: 'company',
    label: 'CRM_KANBAN.RELATIONSHIP.LINKED_COMPANY',
    value:
      props.selectedContact.company?.name ||
      props.selectedContact.additionalAttributes?.companyName,
  },
  {
    key: 'description',
    label: 'CRM_KANBAN.DRAWER.DESCRIPTION_LABEL',
    value: props.selectedContact.additionalAttributes?.description,
  },
  {
    key: 'email',
    label: 'CRM_KANBAN.RELATIONSHIP.EMAIL',
    value: props.selectedContact.email,
  },
  {
    key: 'phone',
    label: 'CRM_KANBAN.RELATIONSHIP.PHONE',
    value: props.selectedContact.phoneNumber,
  },
  {
    key: 'city',
    label: 'CRM_KANBAN.RELATIONSHIP.CITY',
    value: props.selectedContact.additionalAttributes?.city,
  },
  {
    key: 'country',
    label: 'CRM_KANBAN.RELATIONSHIP.COUNTRY',
    value: props.selectedContact.additionalAttributes?.country,
  },
  {
    key: 'role',
    label: 'CRM_KANBAN.RELATIONSHIP.ROLE',
    value: props.selectedContact.customAttributes?.job_title,
  },
  {
    key: 'address',
    label: 'CRM_KANBAN.RELATIONSHIP.ADDRESS',
    value: props.selectedContact.customAttributes?.address,
  },
]);

const getInitialContactData = () => {
  if (!props.selectedContact) return {};
  return { ...props.selectedContact };
};

onMounted(() => {
  Object.assign(contactData.value, getInitialContactData());
});

const createdAt = computed(() => {
  return contactData.value?.createdAt
    ? dynamicTime(contactData.value.createdAt, locale.value)
    : '';
});

const lastActivityAt = computed(() => {
  return contactData.value?.lastActivityAt
    ? dynamicTime(contactData.value.lastActivityAt, locale.value)
    : '';
});

const avatarSrc = computed(() => {
  return avatarUrl.value ? avatarUrl.value : contactData.value?.thumbnail;
});

const handleFormUpdate = updatedData => {
  Object.assign(contactData.value, updatedData);
};

const updateContact = async () => {
  if (props.readOnly) return;
  try {
    const { customAttributes, ...basicContactData } = contactData.value;
    await store.dispatch('contacts/update', basicContactData);
    await store.dispatch(
      'contacts/fetchContactableInbox',
      props.selectedContact.id
    );
    useAlert(t('CONTACTS_LAYOUT.CARD.EDIT_DETAILS_FORM.SUCCESS_MESSAGE'));
  } catch (error) {
    useAlert(t('CONTACTS_LAYOUT.CARD.EDIT_DETAILS_FORM.ERROR_MESSAGE'));
  }
};

const openConfirmDeleteContactDialog = () => {
  confirmDeleteContactDialogRef.value?.dialogRef.open();
};

const handleAvatarUpload = async ({ file, url }) => {
  if (props.readOnly) return;
  avatarFile.value = file;
  avatarUrl.value = url;

  try {
    await store.dispatch('contacts/update', {
      ...contactsFormRef.value?.state,
      avatar: file,
      isFormData: true,
    });
    useAlert(t('CONTACTS_LAYOUT.DETAILS.AVATAR.UPLOAD.SUCCESS_MESSAGE'));
  } catch {
    useAlert(t('CONTACTS_LAYOUT.DETAILS.AVATAR.UPLOAD.ERROR_MESSAGE'));
  }
};

const handleAvatarDelete = async () => {
  if (props.readOnly) return;
  try {
    if (props.selectedContact && props.selectedContact.id) {
      await store.dispatch('contacts/deleteAvatar', props.selectedContact.id);
      useAlert(t('CONTACTS_LAYOUT.DETAILS.AVATAR.DELETE.SUCCESS_MESSAGE'));
    }
    avatarFile.value = null;
    avatarUrl.value = '';
    contactData.value.thumbnail = null;
  } catch (error) {
    useAlert(
      error.message
        ? error.message
        : t('CONTACTS_LAYOUT.DETAILS.AVATAR.DELETE.ERROR_MESSAGE')
    );
  }
};
</script>

<template>
  <div class="flex flex-col items-start gap-8 pb-6">
    <div class="flex flex-col items-start gap-3">
      <Avatar
        :src="avatarSrc || ''"
        :name="selectedContact?.name || ''"
        :size="72"
        :allow-upload="!readOnly"
        @upload="handleAvatarUpload"
        @delete="handleAvatarDelete"
      />
      <div class="flex flex-col gap-1">
        <h3 class="text-base font-medium text-n-slate-12">
          {{ nomeDoContatoNaTela(selectedContact) }}
        </h3>
        <div class="flex flex-col gap-1.5">
          <span
            v-if="selectedContact?.identifier"
            class="inline-flex items-center gap-1 text-sm text-n-slate-11"
          >
            <span class="i-ph-user-gear text-n-slate-10 size-4" />
            {{ selectedContact?.identifier }}
          </span>
          <span class="inline-flex items-center gap-1 text-sm text-n-slate-11">
            <span
              v-if="selectedContact?.identifier"
              class="i-ph-activity text-n-slate-10 size-4"
            />
            <span
              v-tooltip.top="{
                content: exactTimestamp(contactData?.createdAt),
                delay: { show: 500, hide: 0 },
              }"
            >
              {{
                $t('CONTACTS_LAYOUT.DETAILS.CREATED_AT', { date: createdAt })
              }}
            </span>
            {{ $t('CONTACTS_LAYOUT.DETAILS.DATES_SEPARATOR') }}
            <span
              v-tooltip.top="{
                content: exactTimestamp(contactData?.lastActivityAt),
                delay: { show: 500, hide: 0 },
              }"
            >
              {{
                $t('CONTACTS_LAYOUT.DETAILS.LAST_ACTIVITY', {
                  date: lastActivityAt,
                })
              }}
            </span>
          </span>
        </div>
      </div>
      <ContactLabels :contact-id="selectedContact?.id" :read-only="readOnly" />
    </div>
    <slot name="actions" />
    <RecordReadOnly v-if="readOnly" :rows="readOnlyRows" />
    <div v-else class="flex flex-col items-start w-full gap-6">
      <ContactsForm
        ref="contactsFormRef"
        :contact-data="contactData"
        is-details-view
        @update="handleFormUpdate"
      />
      <Button
        :label="t('CONTACTS_LAYOUT.CARD.EDIT_DETAILS_FORM.UPDATE_BUTTON')"
        size="sm"
        :is-loading="isUpdating"
        :disabled="isUpdating || isFormInvalid"
        @click="updateContact"
      />
    </div>
    <RelationshipFields
      :record="selectedContact"
      entity="contact"
      surface="contact_details"
      :read-only="readOnly"
    />
    <SecaoDaRelacao
      v-if="relacaoLigada && selectedContact?.id"
      :contact-id="selectedContact.id"
      :read-only="readOnly"
      :nome="primeiroNomeDoContato(selectedContact)"
    />
    <ContactCustomerSection :contact="selectedContact" :read-only="readOnly" />
    <ContactOptOutSection :contact="selectedContact" :read-only="readOnly" />
    <Policy :permissions="['administrator', 'contact_delete']">
      <div
        class="flex flex-col items-start w-full gap-4 pt-6 border-t border-n-strong"
      >
        <div class="flex flex-col gap-2">
          <h6 class="text-base font-medium text-n-slate-12">
            {{ t('CONTACTS_LAYOUT.DETAILS.DELETE_CONTACT') }}
          </h6>
          <span class="text-sm text-n-slate-11">
            {{ t('APAGAR_CONTATO.UM') }}
          </span>
        </div>
        <Button
          :label="t('CONTACTS_LAYOUT.DETAILS.DELETE_CONTACT')"
          color="ruby"
          @click="openConfirmDeleteContactDialog"
        />
      </div>
      <ConfirmContactDeleteDialog
        ref="confirmDeleteContactDialogRef"
        :selected-contact="selectedContact"
        @go-to-contacts-list="emit('goToContactsList')"
      />
    </Policy>
  </div>
</template>
